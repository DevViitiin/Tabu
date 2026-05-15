// lib/services/services_app/notification_handler.dart
//
// Centraliza o tratamento de taps em notificações FCM.
//
// COMO USAR:
//   1. No main.dart ou no widget raiz autenticado, chame:
//        NotificationHandler.init(context, userData: userData);
//
//   2. Também chame ao abrir o app a partir de uma notificação já encerrada:
//        NotificationHandler.handleInitialMessage(context, userData: userData);
//
// TIPOS SUPORTADOS:
//   • comment  → abre CommentsScreen do post
//   • like     → abre CommentsScreen do post (aba curtidas)
//   • follow   → abre PublicProfileScreen do seguidor
//   • party    → pode ser expandido para abrir detalhe da festa
//
// DEPENDÊNCIAS:
//   firebase_messaging, firebase_database, post_service, post_model,
//   comments_screen, public_profile_screen
// ══════════════════════════════════════════════════════════════════════════════

import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:tabuapp/models/post_model.dart';
import 'package:tabuapp/screens/screens_home/home_screen/perfis/public_profile_screen.dart';
import 'package:tabuapp/screens/screens_home/home_screen/posts/comments_screen.dart';
import 'package:tabuapp/services/services_app/post_service.dart';

class NotificationHandler {
  NotificationHandler._();

  
  // ── Init: escuta taps enquanto o app está em foreground/background ─────────
  static void init(
    BuildContext context, {
    required Map<String, dynamic> userData,
  }) {
    // App em background → usuário toca na notificação
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _handle(context, message.data, userData: userData);
    });
  }

  // ── Trata a notificação que abriu o app do estado terminado ───────────────
  static Future<void> handleInitialMessage(
    BuildContext context, {
    required Map<String, dynamic> userData,
  }) async {
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) {
      // Aguarda a árvore de widgets estar pronta
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handle(context, initial.data, userData: userData);
      });
    }
  }

  // ── Lógica central de roteamento ──────────────────────────────────────────
  static Future<void> _handle(
    BuildContext context,
    Map<String, dynamic> data, {
    required Map<String, dynamic> userData,
  }) async {
    final type       = data['type']       as String? ?? '';
    final targetId   = data['targetId']   as String? ?? '';
    final targetType = data['targetType'] as String? ?? '';
    final actorUid   = data['actorUid']   as String? ?? '';

    switch (type) {

      // ── Comentário → abre CommentsScreen do post ────────────────────────
      case 'comment':
        if (targetId.isEmpty) return;
        await _openComments(context, postId: targetId, userData: userData);
        break;

      // ── Curtida → abre CommentsScreen (o dono vê aba de curtidas) ───────
      case 'like':
        if (targetId.isEmpty) return;
        await _openComments(context, postId: targetId, userData: userData);
        break;

      // ── Seguidor → abre perfil público de quem seguiu ───────────────────
      case 'follow':
        if (actorUid.isEmpty) return;
        await _openProfile(context, uid: actorUid);
        break;

      // ── Festa → pode ser expandido futuramente ───────────────────────────
      case 'party':
        // targetId = festaId — implemente a navegação quando tiver a tela de detalhe
        break;

      default:
        break;
    }
  }

  // ── Busca o post e abre o sheet de comentários ────────────────────────────
  static Future<void> _openComments(
    BuildContext context, {
    required String postId,
    required Map<String, dynamic> userData,
  }) async {
    PostModel? post;
    try {
      post = await PostService.instance.fetchPostById(postId);
    } catch (_) {}

    if (post == null || !context.mounted) return;

    await showCommentsSheet(context, post: post, userData: userData);
  }

  // ── Busca nome/avatar do usuário e abre o perfil público ─────────────────
  static Future<void> _openProfile(
    BuildContext context, {
    required String uid,
  }) async {
    String name = '';
    String? avatar;

    try {
      final snap =
          await FirebaseDatabase.instance.ref('Users/$uid').get();
      if (snap.exists && snap.value != null) {
        final data = Map<dynamic, dynamic>.from(snap.value as Map);
        name   = data['name']   as String? ?? '';
        avatar = data['avatar'] as String?;
      }
    } catch (_) {}

    if (name.isEmpty || !context.mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PublicProfileScreen(
          userId: uid,
          userName: name,
          userAvatar: avatar,
        ),
      ),
    );
  }
}