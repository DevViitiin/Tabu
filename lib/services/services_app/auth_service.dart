import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:tabuapp/services/services_app/presence_service.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseDatabase _database = FirebaseDatabase.instance;

  Stream<User?> get user => _auth.authStateChanges();
  Stream<User?> getcurrentUser() => _auth.userChanges();
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<UserCredential?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      print('[AuthService] 🔄 Iniciando signInWithEmailAndPassword...');
      print('[AuthService] 📧 Email: $email');

      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      final uid = credential.user?.uid;
      print('[AuthService] ✅ Login bem-sucedido! UID: $uid');

      if (uid != null) {
        // Salva FCM token em background (não trava o login)
        _salvarTokenFCM(uid).catchError((e) {
          print('[AuthService] ⚠️ FCM falhou silenciosamente: $e');
        });
      }

      return credential;
    } on FirebaseAuthException catch (e) {
      print('[AuthService] ❌ FirebaseAuthException');
      print('[AuthService] 📋 Code: "${e.code}"');
      print('[AuthService] 📝 Message: "${e.message}"');

      // Normaliza códigos que o Firebase moderno retorna de forma diferente
      String normalizedCode = e.code;

      final msgLower = (e.message ?? '').toLowerCase();
      final codeLower = e.code.toLowerCase();

      if (msgLower.contains('supplied auth credential') ||
          msgLower.contains('malformed or has expired') ||
          msgLower.contains('credential is incorrect') ||
          codeLower.contains('invalid-login-credentials') ||
          codeLower.contains('invalid_login_credentials')) {
        normalizedCode = 'invalid-credential';
        print('[AuthService] 🔄 Código normalizado: ${e.code} → invalid-credential');
      }

      throw Exception('Exception: $normalizedCode');
    } catch (e) {
      print('[AuthService] ❌ Erro genérico no signIn: $e');
      print('[AuthService] 📋 Tipo: ${e.runtimeType}');

      throw Exception('Exception: network-request-failed');
    }
  }

  Future<Map<String, dynamic>?> getUserData(String uid) async {
    final snapshot = await _database.ref('Users/$uid').get();
    if (snapshot.exists && snapshot.value != null) {
      final data = Map<String, dynamic>.from(snapshot.value as Map);
      data['uid'] = uid;
      return data;
    }
    return null;
  }

  Future<UserCredential?> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      if (displayName != null) {
        await credential.user?.updateDisplayName(displayName);
      }

      final uid = credential.user?.uid;

      if (uid != null) {
        await _database.ref('Users/$uid').set({
          'uid': uid,
          'name': displayName ?? '',
          'email': email.trim(),
          'avatar': '',
          'bio': '',
          'isPremium': false,
          'city': '',
          'state': '',
          'partys': 0,
          'reservations': 0,
          'vip_lists': 0,
        });

        await _salvarTokenFCM(uid);
      }

      return credential;
    } on FirebaseAuthException catch (e) {
      print('[AuthService] Registro FirebaseAuthException — code: ${e.code}');
      throw Exception(e.code);
    } catch (e) {
      print('[AuthService] Erro genérico no registro: $e');
      throw Exception('unknown-error');
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw Exception(e.code);
    }
  }

  Future<void> signOut() async {
    await PresenceService.instance.setOffline();
    await FirebaseAuth.instance.signOut();
  }

  Future<void> _salvarTokenFCM(String uid) async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return;

      await _database.ref('Users/$uid/fcmToken').set(token);
      await FirebaseMessaging.instance.subscribeToTopic('novas_festas');

      FirebaseMessaging.instance.onTokenRefresh.listen((novoToken) {
        _database.ref('Users/$uid/fcmToken').set(novoToken);
      });
    } catch (e) {
      print('[AuthService] FCM ignorado: $e');
    }
  }
}