// lib/services/services_app/notification_service.dart
//
// ATENÇÃO: As notificações de follow, like, comment e party
// são criadas exclusivamente por Cloud Functions (triggers RTDB).
// Este serviço é responsável apenas por LEITURA e gerenciamento
// das notificações já existentes no banco.

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:tabuapp/models/notification_model.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _db = FirebaseDatabase.instance;

  DatabaseReference _notificationsRef(String uid) =>
      _db.ref('Notifications/$uid');

  // ══════════════════════════════════════════════════════════════════════════
  //  BUSCAR NOTIFICAÇÕES (paginado)
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<NotificationModel>> fetchNotifications(
    String uid, {
    int limit = 50,
  }) async {
    final snap = await _notificationsRef(uid)
        .orderByChild('created_at')
        .limitToLast(limit)
        .get();

    if (!snap.exists) return [];

    final data = Map<dynamic, dynamic>.from(snap.value as Map);
    final list = <NotificationModel>[];

    for (final entry in data.entries) {
      if (entry.value is! Map) continue;
      try {
        list.add(NotificationModel.fromMap(
          entry.key as String,
          Map<dynamic, dynamic>.from(entry.value as Map),
        ));
      } catch (e) {
        debugPrint('❌ Erro ao parsear notificação: $e');
      }
    }

    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  STREAM DE NOTIFICAÇÕES (tempo real)
  // ══════════════════════════════════════════════════════════════════════════

  Stream<List<NotificationModel>> streamNotifications(String uid) {
    return _notificationsRef(uid).onValue.map((event) {
      if (event.snapshot.value == null) return [];

      final data = Map<dynamic, dynamic>.from(event.snapshot.value as Map);
      final list = <NotificationModel>[];

      for (final entry in data.entries) {
        if (entry.value is! Map) continue;
        try {
          list.add(NotificationModel.fromMap(
            entry.key as String,
            Map<dynamic, dynamic>.from(entry.value as Map),
          ));
        } catch (_) {}
      }

      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  MARCAR COMO LIDA
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> markAsRead(String uid, String notificationId) async {
    await _notificationsRef(uid)
        .child(notificationId)
        .update({'read': true});
    await _updateBadgeCount(uid);
  }

  Future<void> markAllAsRead(String uid) async {
    final snap = await _notificationsRef(uid).get();
    if (!snap.exists) return;

    final updates = <String, dynamic>{};
    final data    = Map<dynamic, dynamic>.from(snap.value as Map);

    for (final key in data.keys) {
      updates['$key/read'] = true;
    }

    if (updates.isNotEmpty) {
      await _notificationsRef(uid).update(updates);
      await _updateBadgeCount(uid);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  DELETAR NOTIFICAÇÃO
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> deleteNotification(String uid, String notificationId) async {
    await _notificationsRef(uid).child(notificationId).remove();
    await _updateBadgeCount(uid);
  }

  Future<void> deleteAllNotifications(String uid) async {
    await _notificationsRef(uid).remove();
    await _db.ref('Users/$uid/unreadNotificationsCount').set(0);
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  BADGE — CONTAGEM DE NÃO LIDAS
  // ══════════════════════════════════════════════════════════════════════════

  Future<int> getUnreadCount(String uid) async {
    final snap =
        await _db.ref('Users/$uid/unreadNotificationsCount').get();
    return snap.value as int? ?? 0;
  }

  Stream<int> streamUnreadCount(String uid) {
    return _db
        .ref('Users/$uid/unreadNotificationsCount')
        .onValue
        .map((event) => event.snapshot.value as int? ?? 0);
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  INTERNO — RECALCULA BADGE APÓS AÇÃO LOCAL
  //  (as Cloud Functions já atualizam o badge ao criar notificações;
  //   este método é chamado apenas após mark/delete no cliente)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _updateBadgeCount(String uid) async {
    final snap = await _notificationsRef(uid).get();
    if (!snap.exists) {
      await _db.ref('Users/$uid/unreadNotificationsCount').set(0);
      return;
    }

    final data = Map<dynamic, dynamic>.from(snap.value as Map);
    int unreadCount = 0;

    for (final entry in data.values) {
      if (entry is Map) {
        final read = entry['read'] as bool? ?? false;
        if (!read) unreadCount++;
      }
    }

    await _db.ref('Users/$uid/unreadNotificationsCount').set(unreadCount);
  }
}