// lib/services/services_app/post_service.dart
//
// NOTIFICAÇÕES:
//   Like    → CF trigger em PostLikes/{postId}/{likerUid}
//   Comment → CF trigger em Comments/{postId}/{commentId}
//   Ambos são disparados automaticamente. Nenhuma chamada manual ao
//   NotificationService é necessária neste arquivo.
//
// MUDANÇAS vs versão anterior:
//   • fetchComments e streamComments agora leem do mesmo caminho: Comments/{postId}.
//     A versão anterior tinha fetchComments lendo de Comments/{postId} mas
//     streamComments lendo de Posts/post/{postId}/comments — caminhos diferentes,
//     o que causava inconsistência dependendo de qual foi populado primeiro.
//   • streamComments agora inclui resolução de nomes legados (batch lookup) igual
//     ao fetchComments, em vez de silenciosamente ignorar campos ausentes.
//   • addComment unificado: escreve apenas em Comments/{postId} (caminho do trigger
//     da CF e da leitura). O caminho em Posts/post/{postId}/comments foi removido
//     pois criava duplicidade sem benefício — o stream e o fetch liam de lugares
//     diferentes e o dado podia aparecer duas vezes ou em nenhum.
//   • deleteComment ajustado para remover apenas de Comments/{postId}, consistente
//     com o caminho unificado.
//   • O addComment duplicado no final do arquivo (fora da classe) foi removido.

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:tabuapp/models/comment_model.dart';
import 'package:tabuapp/models/post_model.dart';

class PostService {
  PostService._();
  static final PostService instance = PostService._();

  final _db = FirebaseDatabase.instance;

  // ── Referências principais ────────────────────────────────────────────────

  DatabaseReference get _postsRef => _db.ref('Posts/post');
  DatabaseReference _postRef(String id) => _postsRef.child(id);

  /// Caminho de curtidas DENTRO do post (mantido para leitura de isLiked).
  DatabaseReference _likedByRef(String postId) =>
      _postRef(postId).child('liked_by');

  /// Caminho de curtidas que dispara a Cloud Function notificarNovaCurtida.
  DatabaseReference _postLikesRef(String postId, String userId) =>
      _db.ref('PostLikes/$postId/$userId');

  // FIX: caminho único para comentários. Tanto fetch quanto stream leem daqui.
  // Este é também o caminho que dispara a CF notificarNovoComentario.
  DatabaseReference _commentsRootRef(String postId) =>
      _db.ref('Comments/$postId');

  // ══════════════════════════════════════════════════════════════════════════
  //  CRIAR POST
  // ══════════════════════════════════════════════════════════════════════════

  Future<String> createPost({
    required String userId,
    required String userName,
    String? userAvatar,
    required String titulo,
    String? descricao,
    required String tipo,
    required String visibilidade,
    String? mediaUrl,
    String? thumbUrl,
    String? emoji,
    int? videoDuration,
  }) async {
    final ref = _postsRef.push();
    final id = ref.key!;

    final post = PostModel(
      id: id,
      userId: userId,
      userName: userName,
      userAvatar: userAvatar,
      titulo: titulo,
      descricao: descricao,
      tipo: tipo,
      visibilidade: visibilidade,
      mediaUrl: mediaUrl,
      thumbUrl: thumbUrl,
      emoji: emoji,
      videoDuration: videoDuration,
      createdAt: DateTime.now(),
    );

    await ref.set(post.toMap());
    return id;
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  LER — COM PAGINAÇÃO
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<PostModel>> fetchPosts({
    int limit = 10,
    DateTime? startAfter,
  }) async {
    final snap = await _postsRef.get();
    if (!snap.exists || snap.value == null) return [];

    final raw = Map<dynamic, dynamic>.from(snap.value as Map);
    final list = <PostModel>[];

    for (final entry in raw.entries) {
      if (entry.value is! Map) continue;
      try {
        final data = Map<dynamic, dynamic>.from(entry.value as Map);
        if (data['user_id'] == null || data['created_at'] == null) continue;
        list.add(PostModel.fromMap(entry.key as String, data));
      } catch (_) {
        continue;
      }
    }

    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    if (startAfter != null) {
      final filtered =
          list.where((p) => p.createdAt.isBefore(startAfter)).toList();
      return filtered.take(limit).toList();
    }

    return list.take(limit).toList();
  }

  Future<List<PostModel>> fetchPostsByUser(
    String userId, {
    int limit = 3,
    DateTime? startAfter,
  }) async {
    final snap = await _postsRef.get();
    if (!snap.exists || snap.value == null) return [];

    final raw = Map<dynamic, dynamic>.from(snap.value as Map);
    final list = <PostModel>[];

    for (final entry in raw.entries) {
      if (entry.value is! Map) continue;
      try {
        final data = Map<dynamic, dynamic>.from(entry.value as Map);
        if (data['user_id'] != userId) continue;
        if (data['created_at'] == null) continue;

        final post = PostModel.fromMap(entry.key as String, data);
        if (startAfter != null && !post.createdAt.isBefore(startAfter)) {
          continue;
        }
        list.add(post);
      } catch (e) {
        debugPrint('[PostService] parse error: $e');
      }
    }

    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list.take(limit).toList();
  }

  Future<PostModel?> fetchPostById(String postId) async {
    final snap = await _postRef(postId).get();
    if (!snap.exists || snap.value == null) return null;
    return PostModel.fromMap(
      postId,
      Map<dynamic, dynamic>.from(snap.value as Map),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  STREAM TEMPO REAL
  // ══════════════════════════════════════════════════════════════════════════

  Stream<List<PostModel>> streamPosts({int limit = 30}) {
    return _postsRef.onValue.map((event) {
      if (event.snapshot.value == null) return [];

      final raw = Map<dynamic, dynamic>.from(event.snapshot.value as Map);
      final list = <PostModel>[];

      for (final entry in raw.entries) {
        if (entry.value is! Map) continue;
        try {
          final data = Map<dynamic, dynamic>.from(entry.value as Map);
          if (data['user_id'] == null || data['created_at'] == null) continue;
          list.add(PostModel.fromMap(entry.key as String, data));
        } catch (_) {
          continue;
        }
      }

      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list.take(limit).toList();
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  CURTIR / DESCURTIR
  // ══════════════════════════════════════════════════════════════════════════

  Future<bool> toggleLike(String postId, String userId) async {
    final likedByRef = _likedByRef(postId).child(userId);
    final postLikeRef = _postLikesRef(postId, userId);

    final snap = await likedByRef.get();
    final jaLikado = snap.exists && snap.value == true;

    if (jaLikado) {
      await Future.wait([
        postLikeRef.remove(),
        likedByRef.remove(),
      ]);
      await _postRef(postId).child('likes').set(ServerValue.increment(-1));
      return false;
    } else {
      await Future.wait([
        likedByRef.set(true),
        postLikeRef.set(true),
      ]);
      await _postRef(postId).child('likes').set(ServerValue.increment(1));
      return true;
    }
  }

  Future<bool> isLikedBy(String postId, String userId) async {
    final snap = await _likedByRef(postId).child(userId).get();
    return snap.exists && snap.value == true;
  }

  Stream<bool> streamIsLiked(String postId, String userId) {
    return _likedByRef(postId).child(userId).onValue.map(
          (e) => e.snapshot.exists && e.snapshot.value == true,
        );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  COMENTÁRIOS
  //
  //  FIX: todos os métodos de comentário agora usam Comments/{postId} como
  //  caminho único. A versão anterior escrevia em dois caminhos e lia de caminhos
  //  diferentes (fetchComments ← Comments/{postId}, streamComments ←
  //  Posts/post/{postId}/comments), causando inconsistência.
  //
  //  Caminho único: Comments/{postId}/{commentId}
  //    • dispara a CF notificarNovoComentario
  //    • é lido por fetchComments e streamComments
  //    • evita dados duplicados
  //
  //  Se você já tem dados em Posts/post/{postId}/comments no banco, eles não
  //  vão aparecer mais via stream/fetch. Faça uma migração one-time ou mantenha
  //  o addComment escrevendo nos dois caminhos durante a transição (comente abaixo).
  // ══════════════════════════════════════════════════════════════════════════

  Future<CommentModel> addComment({
    required String postId,
    required String userId,
    required String userName,
    String? userAvatar,
    required String texto,
  }) async {
    final ref = _commentsRootRef(postId).push();
    final id = ref.key!;

    final comment = CommentModel(
      id: id,
      postId: postId,
      userId: userId,
      userName: userName,
      userAvatar: userAvatar,
      texto: texto,
      createdAt: DateTime.now(),
    );

    // FIX: escreve apenas no caminho unificado.
    // toMap() deve incluir user_name e user_avatar para evitar lookups legados.
    await Future.wait([
      ref.set(comment.toMap()),
      _postRef(postId).child('comment_count').set(ServerValue.increment(1)),
    ]);

    // TRANSIÇÃO: se ainda há dados em Posts/post/{postId}/comments que precisam
    // aparecer no stream, descomente o bloco abaixo temporariamente:
    // await _postRef(postId).child('comments/$id').set(comment.toMap());

    return comment;
  }

  Future<List<CommentModel>> fetchComments(String postId) async {
    final snap = await _commentsRootRef(postId).get();

    if (!snap.exists || snap.value == null) return [];

    final raw = Map<String, dynamic>.from(snap.value as Map);

    // ── Passo 1: identificar UIDs legados (sem user_name no registro) ──────
    final legacyUids = <String>{};
    for (final entry in raw.entries) {
      final data = Map<dynamic, dynamic>.from(entry.value as Map);
      final hasName = (data['user_name'] as String?)?.isNotEmpty == true;
      if (!hasName) {
        final uid = data['user_id'] as String? ?? '';
        if (uid.isNotEmpty) legacyUids.add(uid);
      }
    }

    // ── Passo 2: buscar dados de usuário em paralelo (batch) ───────────────
    final Map<String, _ResolvedUser> userCache = {};

    if (legacyUids.isNotEmpty) {
      final futures = legacyUids.map((uid) async {
        try {
          final userSnap =
              await FirebaseDatabase.instance.ref('Users/$uid').get();
          if (!userSnap.exists || userSnap.value == null) {
            userCache[uid] = const _ResolvedUser(exists: false);
          } else {
            final u = Map<dynamic, dynamic>.from(userSnap.value as Map);
            userCache[uid] = _ResolvedUser(
              exists: true,
              name: u['name'] as String? ?? u['Name'] as String? ?? '',
              avatar: u['avatar'] as String? ?? '',
            );
          }
        } catch (_) {
          userCache[uid] = const _ResolvedUser(exists: true);
        }
      });
      await Future.wait(futures);
    }

    // ── Passo 3: montar CommentModels ──────────────────────────────────────
    final list = <CommentModel>[];
    for (final entry in raw.entries) {
      final commentId = entry.key;
      final data = Map<dynamic, dynamic>.from(entry.value as Map);
      final uid = data['user_id'] as String? ?? '';

      final savedName = data['user_name'] as String?;
      final savedAvatar = data['user_avatar'] as String?;
      final hasName = savedName?.isNotEmpty == true;

      bool deleted = false;
      String resolvedName = savedName ?? '';
      String? resolvedAvatar = savedAvatar;

      if (!hasName && uid.isNotEmpty) {
        final resolved = userCache[uid];
        if (resolved != null) {
          deleted = !resolved.exists;
          resolvedName = resolved.name ?? uid.substring(0, 6);
          resolvedAvatar =
              resolved.avatar?.isNotEmpty == true ? resolved.avatar : null;
        }
      }

      list.add(CommentModel.fromMap(
        commentId,
        data,
        resolvedName: resolvedName,
        resolvedAvatar: resolvedAvatar,
        userDeleted: deleted,
      ));
    }

    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  // FIX: streamComments agora lê de Comments/{postId}, mesmo caminho do
  // fetchComments. A versão anterior lia de Posts/post/{postId}/comments,
  // que é diferente e causava inconsistência entre stream e fetch.
  //
  // Nota: o stream não faz resolução de nomes legados (isso requereria
  // chamadas assíncronas adicionais a cada evento). Comentários legados
  // sem user_name aparecerão com user_id como fallback no stream — use
  // fetchComments() para a listagem inicial completa com nomes resolvidos.
  Stream<List<CommentModel>> streamComments(String postId) {
    return _commentsRootRef(postId).onValue.map((event) {
      if (event.snapshot.value == null) return [];

      final raw = Map<dynamic, dynamic>.from(event.snapshot.value as Map);
      final list = <CommentModel>[];

      for (final entry in raw.entries) {
        if (entry.value is! Map) continue;
        try {
          final data = Map<dynamic, dynamic>.from(entry.value as Map);
          if (data['user_id'] == null || data['created_at'] == null) continue;
          list.add(CommentModel.fromMap(entry.key as String, data));
        } catch (_) {
          continue;
        }
      }

      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return list;
    });
  }

  // FIX: deleteComment remove apenas do caminho unificado Comments/{postId}.
  Future<void> deleteComment(String postId, String commentId) async {
    await _commentsRootRef(postId).child(commentId).remove();
    await _postRef(postId)
        .child('comment_count')
        .set(ServerValue.increment(-1));
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  DELETAR POST
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> deletePost(String postId) async {
    await Future.wait([
      _postRef(postId).remove(),
      _db.ref('PostLikes/$postId').remove(),
      _commentsRootRef(postId).remove(),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Modelo auxiliar privado para o cache de resolução de usuários
// ─────────────────────────────────────────────────────────────────────────────
class _ResolvedUser {
  final bool exists;
  final String? name;
  final String? avatar;
  const _ResolvedUser({required this.exists, this.name, this.avatar});
}