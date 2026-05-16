import 'package:flutter/material.dart';
import 'package:tabuapp/services/services_app/auth_service.dart';

enum AuthStatus { idle, loading, success, error }

class AuthController extends ChangeNotifier {
  final AuthService _authService = AuthService();

  AuthStatus _status = AuthStatus.idle;
  String? _errorMessage;

  AuthStatus get status => _status;
  String? get errorMessage => _errorMessage;
  bool get isLoading => _status == AuthStatus.loading;

  Future<bool> login(String email, String password) async {
    print('═══════════════════════════════════════');
    print('🔐 [AUTH] Iniciando login');
    print('📧 Email: $email');
    print('⏰ Timestamp: ${DateTime.now().toIso8601String()}');
    
    _setStatus(AuthStatus.loading);

    try {
      print('🔄 [AUTH] Chamando signInWithEmail...');
      
      final credential = await _authService.signInWithEmail(
        email: email, 
        password: password
      );
      
      final uid = credential?.user?.uid;
      print('✅ [AUTH] Login bem-sucedido');
      print('👤 UID: $uid');
      print('📧 Email verificado: ${credential?.user?.emailVerified}');
      
      _setStatus(AuthStatus.success);
      print('═══════════════════════════════════════\n');
      return true;
      
    } catch (e) {
      final errorString = e.toString();
      _errorMessage = errorString;
      
      print('❌ [AUTH] Falha no login');
      print('🚨 Erro: $errorString');
      
      // Logs específicos por tipo de erro
      if (errorString.contains('user-not-found')) {
        print('⚠️  Tipo: USUÁRIO NÃO ENCONTRADO');
        print('📧 Email tentado: $email');
        print('💡 Sugestão: Verificar se o usuário está registrado');
      } else if (errorString.contains('wrong-password') || 
                 errorString.contains('invalid-credential')) {
        print('⚠️  Tipo: SENHA INCORRETA / CREDENCIAIS INVÁLIDAS');
        print('📧 Email: $email');
        print('💡 Sugestão: Verificar senha ou usar "Esqueceu a senha?"');
      } else if (errorString.contains('user-disabled')) {
        print('⚠️  Tipo: CONTA DESATIVADA');
        print('📧 Email: $email');
        print('💡 Sugestão: Contatar administrador');
      } else if (errorString.contains('too-many-requests')) {
        print('⚠️  Tipo: MUITAS TENTATIVAS');
        print('⏱️  Sugestão: Aguardar alguns minutos antes de tentar novamente');
      } else if (errorString.contains('network-request-failed')) {
        print('⚠️  Tipo: ERRO DE CONEXÃO');
        print('📡 Sugestão: Verificar conexão com internet');
      } else if (errorString.contains('invalid-email')) {
        print('⚠️  Tipo: EMAIL INVÁLIDO');
        print('📧 Email tentado: $email');
      } else {
        print('⚠️  Tipo: ERRO DESCONHECIDO');
      }
      
      _setStatus(AuthStatus.error);
      print('═══════════════════════════════════════\n');
      return false;
    }
  }

  Future<bool> register(String email, String password, String name) async {
    print('═══════════════════════════════════════');
    print('📝 [AUTH] Iniciando registro');
    print('📧 Email: $email');
    print('👤 Nome: $name');
    print('⏰ Timestamp: ${DateTime.now().toIso8601String()}');
    
    _setStatus(AuthStatus.loading);

    try {
      print('🔄 [AUTH] Chamando registerWithEmail...');
      
      final credential = await _authService.registerWithEmail(
        email: email,
        password: password,
        displayName: name,
      );
      
      final uid = credential?.user?.uid;
      print('✅ [AUTH] Registro bem-sucedido');
      print('👤 UID criado: $uid');
      print('📧 Email: $email');
      print('💾 Usuário salvo no Realtime Database');
      
      _setStatus(AuthStatus.success);
      print('═══════════════════════════════════════\n');
      return true;
      
    } catch (e) {
      final errorString = e.toString();
      _errorMessage = errorString;
      
      print('❌ [AUTH] Falha no registro');
      print('🚨 Erro: $errorString');
      
      // Logs específicos por tipo de erro
      if (errorString.contains('email-already-in-use')) {
        print('⚠️  Tipo: EMAIL JÁ CADASTRADO');
        print('📧 Email: $email');
        print('💡 Sugestão: Usar login ou recuperar senha');
      } else if (errorString.contains('weak-password')) {
        print('⚠️  Tipo: SENHA FRACA');
        print('💡 Sugestão: Senha deve ter pelo menos 6 caracteres');
      } else if (errorString.contains('invalid-email')) {
        print('⚠️  Tipo: EMAIL INVÁLIDO');
        print('📧 Email tentado: $email');
      } else if (errorString.contains('network-request-failed')) {
        print('⚠️  Tipo: ERRO DE CONEXÃO');
        print('📡 Sugestão: Verificar conexão com internet');
      } else {
        print('⚠️  Tipo: ERRO DESCONHECIDO');
      }
      
      _setStatus(AuthStatus.error);
      print('═══════════════════════════════════════\n');
      return false;
    }
  }

  Future<void> logout() async {
    print('═══════════════════════════════════════');
    print('🚪 [AUTH] Iniciando logout');
    print('⏰ Timestamp: ${DateTime.now().toIso8601String()}');
    
    try {
      await _authService.signOut();
      _setStatus(AuthStatus.idle);
      
      print('✅ [AUTH] Logout realizado com sucesso');
      print('👤 Usuário desconectado');
      print('🔌 Presença offline atualizada');
      
    } catch (e) {
      print('❌ [AUTH] Erro ao fazer logout: $e');
    }
    
    print('═══════════════════════════════════════\n');
  }

  void _setStatus(AuthStatus status) {
    final statusName = status.toString().split('.').last.toUpperCase();
    print('🔄 [AUTH] Status alterado: $statusName');
    _status = status;
    notifyListeners();
  }
}