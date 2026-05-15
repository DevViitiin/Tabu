// lib/services/services_app/chat_presence_manager.dart
//
// Gerenciador robusto de presença para o ChatRoom
// Garante que o usuário seja marcado offline em QUALQUER cenário de saída

import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dartz/dartz.dart' as ConnectivityResult;
import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:tabuapp/services/services_app/tabu_chat_service.dart';

class ChatPresenceManager {
  final String chatId;
  final String myUid;
  final TabuChatService _chatService = TabuChatService();
  
  Timer? _heartbeatTimer;
  StreamSubscription? _connectivitySub;
  bool _isActive = false;
  
  ChatPresenceManager({
    required this.chatId,
    required this.myUid,
  });

  // ══════════════════════════════════════════════════════════════════════════
  // INICIALIZAÇÃO
  // ══════════════════════════════════════════════════════════════════════════
  
  Future<void> start() async {
    if (_isActive) return;
    _isActive = true;
    
    // 1️⃣ Marca como online (global + chat específico)
    await _setOnline();
    
    // 2️⃣ Configura heartbeat para manter presença ativa
    _startHeartbeat();
    
    // 3️⃣ Monitora conexão de internet
    _monitorConnectivity();
    
    debugPrint('[ChatPresence] ✅ Iniciado para $myUid no chat $chatId');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // FINALIZAÇÃO (OFFLINE)
  // ══════════════════════════════════════════════════════════════════════════
  
  Future<void> stop() async {
    if (!_isActive) return;
    _isActive = false;
    
    // 1️⃣ Cancela timers e listeners
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    
    // 2️⃣ Marca como offline IMEDIATAMENTE
    await _setOffline();
    
    debugPrint('[ChatPresence] 🔴 Parado para $myUid no chat $chatId');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MARCA ONLINE (com proteção onDisconnect)
  // ══════════════════════════════════════════════════════════════════════════
  
  Future<void> _setOnline() async {
    try {
      // Marca presença GLOBAL (visível em qualquer tela)
      await _chatService.setGlobalOnline(myUid);
      
      // Marca presença no CHAT ESPECÍFICO
      await _chatService.setOnline(chatId, myUid);
      
      debugPrint('[ChatPresence] 🟢 Online: $myUid');
    } catch (e) {
      debugPrint('[ChatPresence] ❌ Erro ao marcar online: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MARCA OFFLINE (forçado)
  // ══════════════════════════════════════════════════════════════════════════
  
  Future<void> _setOffline() async {
    try {
      // Marca presença GLOBAL como offline
      await _chatService.setGlobalOffline(myUid);
      
      // Marca presença no CHAT ESPECÍFICO como offline
      await _chatService.setOffline(chatId, myUid);
      
      debugPrint('[ChatPresence] 🔴 Offline: $myUid');
    } catch (e) {
      debugPrint('[ChatPresence] ❌ Erro ao marcar offline: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HEARTBEAT - Mantém presença ativa a cada 25 segundos
  // ══════════════════════════════════════════════════════════════════════════
  
  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    
    // Atualiza timestamp a cada 25 segundos
    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) async {
        if (!_isActive) return;
        
        try {
          // Atualiza apenas o last_seen sem mudar status
          final db = FirebaseDatabase.instance;
          await db.ref('Users/$myUid/presence/last_seen').set(ServerValue.timestamp);
          await db.ref('Chats/$chatId/participants/$myUid/last_seen').set(ServerValue.timestamp);
        } catch (e) {
          debugPrint('[ChatPresence] ⚠️ Heartbeat falhou: $e');
        }
      },
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MONITORA CONEXÃO - Marca offline se perder internet
  // ══════════════════════════════════════════════════════════════════════════
  
  void _monitorConnectivity() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((result) {
      if (result == ConnectivityResult.none) {
        debugPrint('[ChatPresence] 📡 Sem conexão detectada');
        // O Firebase onDisconnect já vai cuidar disso, mas força por garantia
        _setOffline();
      } else if (_isActive) {
        debugPrint('[ChatPresence] 📡 Conexão restaurada');
        _setOnline();
      }
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PAUSE/RESUME - Para usar com lifecycle do app
  // ══════════════════════════════════════════════════════════════════════════
  
  Future<void> pause() async {
    debugPrint('[ChatPresence] ⏸️ Pausando presença');
    _heartbeatTimer?.cancel();
    await _setOffline();
  }

  Future<void> resume() async {
    if (!_isActive) return;
    debugPrint('[ChatPresence] ▶️ Resumindo presença');
    await _setOnline();
    _startHeartbeat();
  }
}