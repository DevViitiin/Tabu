// lib/features/search/data/datasources/search_remote_datasource.dart
//
// Alterações em relação à versão anterior:
//  • fetchUsers, fetchUsersByProximity: recebem e aplicam blockedIds
//  • _fetchAllUsersFromFirebase: filtra uid == myUid e blockedIds antes de montar lista
//  • Cache keys incluem blockedIds.length para invalidação automática quando lista muda
//  • invalidateUserCache: cobre prefixos 'users_all_', 'users_page_', 'users_prox_'

import 'dart:math';
import 'package:firebase_database/firebase_database.dart';
import 'package:tabuapp/features/search/data/models/paginated_users_result.dart';
import 'package:tabuapp/features/search/data/models/user_search_model.dart';
import 'package:tabuapp/features/search/data/models/party_search_model.dart';
import 'package:tabuapp/services/services_app/cache_service.dart';

class SearchRemoteDataSource {
  final FirebaseDatabase _database;
  final CacheService _cache;

  static const int pageSize = 10;
  static const cacheTTL = Duration(minutes: 5);

  SearchRemoteDataSource({
    required FirebaseDatabase database,
    required CacheService cache,
  })  : _database = database,
        _cache = cache;

  // ══════════════════════════════════════════════════════════════════════════
  //  USUÁRIOS - PAGINAÇÃO
  // ══════════════════════════════════════════════════════════════════════════

  Future<PaginatedResultModel<UserSearchModel>> fetchUsers({
    required String myUid,
    required Set<String> followingIds,
    Set<String> blockedIds = const {},
    int page = 0,
    String? query,
    String? estadoSigla,
    String? cidadeNome,
  }) async {
    final cacheKey = _buildUsersCacheKey(
      myUid: myUid,
      page: page,
      query: query,
      estadoSigla: estadoSigla,
      cidadeNome: cidadeNome,
      blockedCount: blockedIds.length,
    );

    final cached = _cache.get<PaginatedResultModel<UserSearchModel>>(cacheKey);
    if (cached != null) return cached;

    final allUsers = await _fetchAllUsersFromFirebase(
      myUid,
      followingIds,
      blockedIds,
    );

    var filtered = _applyUserFilters(
      users: allUsers,
      query: query,
      estadoSigla: estadoSigla,
      cidadeNome: cidadeNome,
    );

    final totalCount = filtered.length;
    final totalPages = (totalCount / pageSize).ceil();
    final hasMore = page < totalPages - 1;

    final startIndex = page * pageSize;
    final endIndex = min(startIndex + pageSize, totalCount);

    final pageUsers = startIndex < totalCount
        ? filtered.sublist(startIndex, endIndex)
        : <UserSearchModel>[];

    final result = PaginatedResultModel<UserSearchModel>(
      items: pageUsers,
      page: page,
      pageSize: pageSize,
      totalCount: totalCount,
      hasMore: hasMore,
    );

    _cache.set(cacheKey, result, ttl: cacheTTL);

    return result;
  }

  /// Busca todos os usuários do Firebase, excluindo o próprio usuário e
  /// todos os IDs em [blockedIds] (bloqueados em ambas as direções).
  Future<List<UserSearchModel>> _fetchAllUsersFromFirebase(
    String myUid,
    Set<String> followingIds,
    Set<String> blockedIds,
  ) async {
    final cacheKey = 'users_all_${myUid}_${blockedIds.length}';
    final cached = _cache.get<List<UserSearchModel>>(cacheKey);
    if (cached != null) return cached;

    final snapshot = await _database.ref('Users').get();
    if (!snapshot.exists || snapshot.value == null) return [];

    final raw = Map<dynamic, dynamic>.from(snapshot.value as Map);
    final list = <UserSearchModel>[];

    for (final entry in raw.entries) {
      if (entry.value is! Map) continue;

      final uid = entry.key as String;

      // Exclui o próprio usuário
      if (uid == myUid) continue;

      // Exclui usuários bloqueados (ambas as direções já resolvidas pelo BlockProvider)
      if (blockedIds.contains(uid)) continue;

      final data = Map<String, dynamic>.from(entry.value as Map);
      final name = (data['name'] as String? ?? '').trim();
      if (name.isEmpty) continue;

      list.add(UserSearchModel.fromFirebase(uid, data));
    }

    // Ordena: seguindo primeiro, depois alfabético
    list.sort((a, b) {
      final aFollow = followingIds.contains(a.uid) ? 0 : 1;
      final bFollow = followingIds.contains(b.uid) ? 0 : 1;
      if (aFollow != bFollow) return aFollow.compareTo(bFollow);
      return a.name.compareTo(b.name);
    });

    _cache.set(cacheKey, list, ttl: const Duration(minutes: 3));

    return list;
  }

  List<UserSearchModel> _applyUserFilters({
    required List<UserSearchModel> users,
    String? query,
    String? estadoSigla,
    String? cidadeNome,
  }) {
    var filtered = users;

    if (estadoSigla != null && estadoSigla.isNotEmpty) {
      final s = _normalize(estadoSigla);
      filtered = filtered.where((u) => _normalize(u.state) == s).toList();
    }

    if (cidadeNome != null && cidadeNome.isNotEmpty) {
      final c = _normalize(cidadeNome);
      filtered = filtered.where((u) => _normalize(u.city) == c).toList();
    }

    if (query != null && query.trim().isNotEmpty) {
      filtered = _filterAndRankByQuery(filtered, query.trim());
    }

    return filtered;
  }

  List<UserSearchModel> _filterAndRankByQuery(
    List<UserSearchModel> users,
    String query,
  ) {
    final q = query.trim();
    if (q.isEmpty) return users;

    final scored = <MapEntry<UserSearchModel, int>>[];

    for (final u in users) {
      final nameScore = _score(u.name, q) * 3;
      final bioScore = _score(u.bio, q);
      final total = nameScore + bioScore;

      if (total > 0) {
        scored.add(MapEntry(u, total));
      }
    }

    scored.sort((a, b) {
      if (b.value != a.value) return b.value.compareTo(a.value);
      return a.key.name.compareTo(b.key.name);
    });

    return scored.map((e) => e.key).toList();
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  USUÁRIOS - PROXIMIDADE
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<UserSearchModel>> fetchUsersByProximity({
    required String myUid,
    required Set<String> followingIds,
    Set<String> blockedIds = const {},
    required double latitude,
    required double longitude,
    required double radiusKm,
    String? query,
  }) async {
    final cacheKey = 'users_prox_${myUid}_'
        '${latitude.toStringAsFixed(3)}_${longitude.toStringAsFixed(3)}_'
        '${radiusKm}_${blockedIds.length}_$query';

    final cached = _cache.get<List<UserSearchModel>>(cacheKey);
    if (cached != null) return cached;

    final allUsers = await _fetchAllUsersFromFirebase(
      myUid,
      followingIds,
      blockedIds,
    );

    var nearby = allUsers.where((u) {
      if (u.latitude == null || u.longitude == null) return false;
      final distance = _calculateDistance(
        latitude,
        longitude,
        u.latitude!,
        u.longitude!,
      );
      return distance <= radiusKm;
    }).toList();

    nearby.sort((a, b) {
      final distA =
          _calculateDistance(latitude, longitude, a.latitude!, a.longitude!);
      final distB =
          _calculateDistance(latitude, longitude, b.latitude!, b.longitude!);
      return distA.compareTo(distB);
    });

    if (query != null && query.trim().isNotEmpty) {
      nearby = _filterAndRankByQuery(nearby, query.trim());
    }

    _cache.set(cacheKey, nearby, ttl: const Duration(minutes: 2));

    return nearby;
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  FESTAS - PAGINAÇÃO
  // ══════════════════════════════════════════════════════════════════════════

  Future<PaginatedResultModel<PartySearchModel>> fetchParties({
    int page = 0,
    String? query,
    String? estadoSigla,
    String? cidadeNome,
    String? bairro,
  }) async {
    final cacheKey = _buildPartiesCacheKey(
      page: page,
      query: query,
      estadoSigla: estadoSigla,
      cidadeNome: cidadeNome,
      bairro: bairro,
    );

    final cached = _cache.get<PaginatedResultModel<PartySearchModel>>(cacheKey);
    if (cached != null) return cached;

    final allParties = await _fetchAllPartiesFromFirebase();

    var filtered = _applyPartyFilters(
      parties: allParties,
      query: query,
      estadoSigla: estadoSigla,
      cidadeNome: cidadeNome,
      bairro: bairro,
    );

    final totalCount = filtered.length;
    final totalPages = (totalCount / pageSize).ceil();
    final hasMore = page < totalPages - 1;

    final startIndex = page * pageSize;
    final endIndex = min(startIndex + pageSize, totalCount);

    final pageParties = startIndex < totalCount
        ? filtered.sublist(startIndex, endIndex)
        : <PartySearchModel>[];

    final result = PaginatedResultModel<PartySearchModel>(
      items: pageParties,
      page: page,
      pageSize: pageSize,
      totalCount: totalCount,
      hasMore: hasMore,
    );

    _cache.set(cacheKey, result, ttl: cacheTTL);

    return result;
  }

  Future<List<PartySearchModel>> _fetchAllPartiesFromFirebase() async {
    const cacheKey = 'parties_all';
    final cached = _cache.get<List<PartySearchModel>>(cacheKey);
    if (cached != null) return cached;

    final snapshot = await _database.ref('Festas').get();
    if (!snapshot.exists || snapshot.value == null) return [];

    final raw = Map<dynamic, dynamic>.from(snapshot.value as Map);
    final list = <PartySearchModel>[];

    for (final entry in raw.entries) {
      if (entry.value is! Map) continue;
      final id = entry.key as String;
      final data = Map<String, dynamic>.from(entry.value as Map);
      list.add(PartySearchModel.fromFirebase(id, data));
    }

    list.sort((a, b) => b.dataInicio.compareTo(a.dataInicio));

    _cache.set(cacheKey, list, ttl: const Duration(minutes: 3));

    return list;
  }

  List<PartySearchModel> _applyPartyFilters({
    required List<PartySearchModel> parties,
    String? query,
    String? estadoSigla,
    String? cidadeNome,
    String? bairro,
  }) {
    var filtered = parties;

    if (estadoSigla != null && estadoSigla.isNotEmpty) {
      final s = _normalize(estadoSigla);
      filtered = filtered
          .where((p) => p.estado != null && _normalize(p.estado!) == s)
          .toList();
    }

    if (cidadeNome != null && cidadeNome.isNotEmpty) {
      final c = _normalize(cidadeNome);
      filtered = filtered
          .where((p) => p.cidade != null && _normalize(p.cidade!) == c)
          .toList();
    }

    if (bairro != null && bairro.isNotEmpty) {
      final b = _normalize(bairro);
      filtered = filtered
          .where((p) => p.bairro != null && _normalize(p.bairro!).contains(b))
          .toList();
    }

    if (query != null && query.trim().isNotEmpty) {
      filtered = _filterAndRankPartiesByQuery(filtered, query.trim());
    }

    return filtered;
  }

  List<PartySearchModel> _filterAndRankPartiesByQuery(
    List<PartySearchModel> parties,
    String query,
  ) {
    final q = query.trim();
    if (q.isEmpty) return parties;

    final scored = <MapEntry<PartySearchModel, int>>[];

    for (final p in parties) {
      final nomeScore = _score(p.nome, q) * 3;
      final descScore = p.descricao != null ? _score(p.descricao!, q) : 0;
      final localScore = p.local != null ? _score(p.local!, q) : 0;
      final total = nomeScore + descScore + localScore;

      if (total > 0) {
        scored.add(MapEntry(p, total));
      }
    }

    scored.sort((a, b) {
      if (b.value != a.value) return b.value.compareTo(a.value);
      return a.key.nome.compareTo(b.key.nome);
    });

    return scored.map((e) => e.key).toList();
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  FESTAS - PROXIMIDADE
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<PartySearchModel>> fetchPartiesByProximity({
    required double latitude,
    required double longitude,
    required double radiusKm,
    String? query,
  }) async {
    final cacheKey = 'parties_prox_'
        '${latitude.toStringAsFixed(3)}_${longitude.toStringAsFixed(3)}_'
        '${radiusKm}_$query';

    final cached = _cache.get<List<PartySearchModel>>(cacheKey);
    if (cached != null) return cached;

    final allParties = await _fetchAllPartiesFromFirebase();

    var nearby = allParties.where((p) {
      if (p.latitude == null || p.longitude == null) return false;
      final distance =
          _calculateDistance(latitude, longitude, p.latitude!, p.longitude!);
      return distance <= radiusKm;
    }).toList();

    nearby.sort((a, b) {
      final distA =
          _calculateDistance(latitude, longitude, a.latitude!, a.longitude!);
      final distB =
          _calculateDistance(latitude, longitude, b.latitude!, b.longitude!);
      return distA.compareTo(distB);
    });

    if (query != null && query.trim().isNotEmpty) {
      nearby = _filterAndRankPartiesByQuery(nearby, query.trim());
    }

    _cache.set(cacheKey, nearby, ttl: const Duration(minutes: 2));

    return nearby;
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  INVALIDAÇÃO DE CACHE
  // ══════════════════════════════════════════════════════════════════════════

  void invalidateUsersCache() => _cache.removeByPrefix('users_');

  void invalidateUserCache(String myUid) {
    _cache.removeByPrefix('users_all_$myUid');
    _cache.removeByPrefix('users_page_$myUid');
    _cache.removeByPrefix('users_prox_$myUid');
  }

  void invalidatePartiesCache() => _cache.removeByPrefix('parties_');

  // ══════════════════════════════════════════════════════════════════════════
  //  UTILITÁRIOS
  // ══════════════════════════════════════════════════════════════════════════

  String _buildUsersCacheKey({
    required String myUid,
    required int page,
    String? query,
    String? estadoSigla,
    String? cidadeNome,
    int blockedCount = 0,
  }) {
    return 'users_page_${myUid}_${page}_'
        '${query ?? 'null'}_${estadoSigla ?? 'null'}_${cidadeNome ?? 'null'}_b$blockedCount';
  }

  String _buildPartiesCacheKey({
    required int page,
    String? query,
    String? estadoSigla,
    String? cidadeNome,
    String? bairro,
  }) {
    return 'parties_page_${page}_'
        '${query ?? 'null'}_${estadoSigla ?? 'null'}_'
        '${cidadeNome ?? 'null'}_${bairro ?? 'null'}';
  }

  static String _normalize(String s) {
    const accents = 'àáâãäåæçèéêëìíîïðñòóôõöøùúûüýþÿ';
    const normal = 'aaaaaaeceeeeiiiidnoooooouuuuyby';
    var r = s.toLowerCase();
    for (int i = 0; i < accents.length; i++) {
      r = r.replaceAll(accents[i], i < normal.length ? normal[i] : '');
    }
    return r;
  }

  static int _score(String candidate, String query) {
    if (candidate.isEmpty || query.isEmpty) return 0;

    final c = _normalize(candidate);
    final q = _normalize(query);

    if (c == q) return 100;
    if (c.startsWith(q)) return 80;
    if (c.contains(q)) return 60;

    final queryTokens =
        q.split(RegExp(r'\s+')).where((t) => t.length >= 2).toList();

    if (queryTokens.isNotEmpty) {
      if (queryTokens.every((t) => c.contains(t))) return 50;
      if (queryTokens.any((t) => c.contains(t))) return 30;
    }

    final candidateWords = c.split(RegExp(r'\s+'));
    if (candidateWords.any((w) => w.startsWith(q))) return 40;

    return 0;
  }

  static double _calculateDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const R = 6371.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);

    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRadians(lat1)) *
            cos(_toRadians(lat2)) *
            sin(dLon / 2) *
            sin(dLon / 2);

    final c = 2 * asin(sqrt(a));
    return R * c;
  }

  static double _toRadians(double degrees) => degrees * pi / 180.0;
}