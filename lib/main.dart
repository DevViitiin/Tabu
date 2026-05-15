// lib/main.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'package:tabuapp/controllers/controllers_authentication/auth_controller.dart';
import 'package:tabuapp/controllers/controllers_app/tabu_chat_controller.dart';
import 'package:tabuapp/controllers/controllers_app/tabu_shell_controller.dart';
import 'package:tabuapp/core/providers/block_provider.dart';
import 'package:tabuapp/core/theme/tabu_theme.dart';
import 'package:tabuapp/firebase_options.dart';
import 'package:tabuapp/utils/notification_handler.dart';
import 'package:tabuapp/services/services_app/presence_service.dart';
import 'routes/auth_guard.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ══════════════════════════════════════════════════════════════════════════
  // MODO IMERSIVO TOTAL - SEM NAVIGATION BAR NUNCA
  // ══════════════════════════════════════════════════════════════════════════

  await SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.immersiveSticky,
  );

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // ══════════════════════════════════════════════════════════════════════════
  // INICIALIZAÇÃO DO FIREBASE
  // ══════════════════════════════════════════════════════════════════════════

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Listener de presença + notificações ao logar/deslogar
  FirebaseAuth.instance.authStateChanges().listen((user) {
    if (user != null) {
      PresenceService.instance.init();
    } else {
      PresenceService.instance.setOffline();
      // Limpa token FCM no logout
      NotificationHandler.clearOnLogout();
    }
  });

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<TabuShellController>(
          create: (_) => TabuShellController.instance..initialize(),
        ),
        
        ChangeNotifierProvider<TabuChatController>(
          create: (_) => TabuChatController(),
        ),
        
        ChangeNotifierProvider(create: (_) => AuthController()),
        ChangeNotifierProvider(create: (_) => BlockProvider(myUserId: '')),
      ],
      child: const MyApp(),
    ),
  );
}

// ══════════════════════════════════════════════════════════════════════════════
//  IMMERSIVE SCAFFOLD — mantém a barra de sistema transparente em toda tela
// ══════════════════════════════════════════════════════════════════════════════
class ImmersiveScaffold extends StatelessWidget {
  final Widget child;

  const ImmersiveScaffold({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: child,
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  MY APP
// ══════════════════════════════════════════════════════════════════════════════
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: TabuTheme.main,
      builder: (context, child) {
        return ImmersiveScaffold(child: child!);
      },
      home: const NotificationAwareAuthGuard(),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  NOTIFICATION AWARE AUTH GUARD
//  Wrapper que inicializa o NotificationHandler assim que o usuário loga.
//  Não altera nenhuma lógica de autenticação existente.
// ══════════════════════════════════════════════════════════════════════════════
class NotificationAwareAuthGuard extends StatefulWidget {
  const NotificationAwareAuthGuard({super.key});

  @override
  State<NotificationAwareAuthGuard> createState() =>
      _NotificationAwareAuthGuardState();
}

class _NotificationAwareAuthGuardState
    extends State<NotificationAwareAuthGuard> {
  @override
  void initState() {
    super.initState();
    _listenToAuthAndInitNotifications();
  }

  void _listenToAuthAndInitNotifications() {
    FirebaseAuth.instance.authStateChanges().listen((user) async {
      if (user == null) return;
      if (!mounted) return;

      final userData = {
        'uid':   user.uid,
        'email': user.email ?? '',
      };
      final blockProvider = Provider.of<BlockProvider>(context, listen: false);
      await blockProvider.init();

      // ✅ Inicializa o handler de notificações (FCM token, listeners, etc.)
      await NotificationHandler.init(context, userData: userData);

      // ✅ Trata app que foi aberto ao tocar em notificação quando estava encerrado
      if (mounted) {
        await NotificationHandler.handleInitialMessage(
          context,
          userData: userData,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // ✅ Mantém sua tela original — não muda nada no fluxo de autenticação
    return const AuthGuard();
  }
}