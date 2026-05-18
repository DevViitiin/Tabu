import 'dart:math' as math;
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tabuapp/core/theme/tabu_theme.dart';
import 'package:tabuapp/screens/screens_auth/login_screen/login_screen.dart';
import 'package:tabuapp/screens/screens_auth/requests_code_screen/requests_code_screen.dart';

// ─── Access Code Screen ───────────────────────────────────────────────────────
class AccessCodeScreen extends StatefulWidget {
  const AccessCodeScreen({super.key});
  @override
  State<AccessCodeScreen> createState() => _AccessCodeScreenState();
}

class _AccessCodeScreenState extends State<AccessCodeScreen>
    with TickerProviderStateMixin {
  late AnimationController _bgController;
  late AnimationController _entryController;
  late AnimationController _pulseController;
  late AnimationController _successController;
  late AnimationController _errorShakeController;
  late AnimationController _cursorController;

  late Animation<double> _fade;
  late Animation<Offset> _slide;
  late Animation<double> _pulse;
  late Animation<double> _successScale;
  late Animation<double> _successFade;
  late Animation<double> _shakeAnim;
  late Animation<double> _cursorAnim;

  static const int _codeLength = 6;

  // Estado dos dígitos (sem TextField/TextEditingController)
  final List<String> _digits = List.filled(_codeLength, '');
  int _activeIndex = 0;
  final FocusNode _keyboardFocus = FocusNode();

  bool _isLoading = false;
  bool _hasError = false;
  bool _isSuccess = false;
  String _errorMsg = '';

  String get _fullCode => _digits.join();
  bool get _codeComplete => _digits.every((d) => d.isNotEmpty);

  @override
  void initState() {
    super.initState();

    _bgController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 15),
    )..repeat(reverse: true);

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..forward();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    )..repeat(reverse: true);

    _successController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _errorShakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    _cursorController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _fade = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.0, 1.0, curve: Curves.easeOutCubic),
    );

    _slide = Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero)
        .animate(CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.0, 1.0, curve: Curves.easeOutCubic),
    ));

    _pulse = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _successScale = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _successController, curve: Curves.elasticOut),
    );

    _successFade = CurvedAnimation(
      parent: _successController,
      curve: Curves.easeOut,
    );

    _shakeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _errorShakeController, curve: Curves.elasticOut),
    );

    _cursorAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _cursorController, curve: Curves.easeInOut),
    );

    // Foca o nó de teclado invisível ao abrir a tela
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _keyboardFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _bgController.dispose();
    _entryController.dispose();
    _pulseController.dispose();
    _successController.dispose();
    _errorShakeController.dispose();
    _cursorController.dispose();
    _keyboardFocus.dispose();
    super.dispose();
  }

  // ── Lógica de entrada de dígitos ──────────────────────────────────────────

  void _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return;

    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.backspace) {
      setState(() {
        _hasError = false;
        if (_digits[_activeIndex].isNotEmpty) {
          _digits[_activeIndex] = '';
        } else if (_activeIndex > 0) {
          _activeIndex--;
          _digits[_activeIndex] = '';
        }
      });
      return;
    }

    if (key == LogicalKeyboardKey.arrowLeft && _activeIndex > 0) {
      setState(() => _activeIndex--);
      return;
    }

    if (key == LogicalKeyboardKey.arrowRight &&
        _activeIndex < _codeLength - 1) {
      setState(() => _activeIndex++);
      return;
    }

    final char = event.character;
    if (char != null && RegExp(r'[a-zA-Z0-9]').hasMatch(char)) {
      setState(() {
        _hasError = false;
        _digits[_activeIndex] = char.toUpperCase();
        if (_activeIndex < _codeLength - 1) {
          _activeIndex++;
        } else if (_codeComplete) {
          _keyboardFocus.unfocus();
          _validateCode();
        }
      });
    }
  }

  void _tapBox(int index) {
    setState(() => _activeIndex = index);
    _keyboardFocus.requestFocus();
  }

  // ── Validação ─────────────────────────────────────────────────────────────

  Future<void> _validateCode() async {
    if (!_codeComplete || _isLoading) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMsg = '';
    });

    try {
      final snapshot =
          await FirebaseDatabase.instance.ref('Invitation_code').get();

      if (!mounted) return;

      final validCode = snapshot.value?.toString().toUpperCase() ?? '';
      final inputCode = _fullCode.toUpperCase();

      if (inputCode == validCode) {
        setState(() {
          _isLoading = false;
          _isSuccess = true;
        });
        _successController.forward();
        HapticFeedback.heavyImpact();
      } else {
        setState(() {
          _isLoading = false;
          _hasError = true;
          _errorMsg = 'Código inválido ou expirado';
        });
        HapticFeedback.vibrate();
        _errorShakeController.forward(from: 0);
        Future.delayed(const Duration(milliseconds: 900), () {
          if (!mounted) return;
          setState(() {
            for (int i = 0; i < _codeLength; i++) {
              _digits[i] = '';
            }
            _activeIndex = 0;
            _hasError = false;
          });
          _keyboardFocus.requestFocus();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMsg = 'Erro ao verificar código';
      });
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: TabuColors.bg,
      body: GestureDetector(
        onTap: () => _keyboardFocus.requestFocus(),
        child: Stack(
          children: [
            // Fundo animado
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _bgController,
                builder: (_, __) => CustomPaint(
                  painter: _FundoModernoPainter(progress: _bgController.value),
                ),
              ),
            ),
            // Linha neon no topo
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                height: 2.5,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    Colors.transparent,
                    TabuColors.rosaPrincipal.withOpacity(0.5),
                    TabuColors.rosaPrincipal,
                    TabuColors.rosaClaro,
                    TabuColors.rosaPrincipal,
                    TabuColors.rosaPrincipal.withOpacity(0.5),
                    Colors.transparent,
                  ]),
                  boxShadow: [
                    BoxShadow(
                      color: TabuColors.rosaPrincipal.withOpacity(0.4),
                      blurRadius: 8,
                      spreadRadius: 1,
                    )
                  ],
                ),
              ),
            ),
            // Keyboard listener invisível
            KeyboardListener(
              focusNode: _keyboardFocus,
              onKeyEvent: _handleKey,
              child: const SizedBox.shrink(),
            ),
            SafeArea(
              child: FadeTransition(
                opacity: _fade,
                child: SlideTransition(
                  position: _slide,
                  child: _isSuccess
                      ? _buildSuccessState(theme)
                      : _buildCodeEntry(theme),
                ),
              ),
            ),
            // Loading overlay
            if (_isLoading)
              Positioned.fill(
                child: Container(
                  color: TabuColors.bg.withOpacity(0.85),
                  child: Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: TabuColors.bgCard,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: TabuColors.border, width: 1),
                        boxShadow: [
                          BoxShadow(
                            color: TabuColors.rosaPrincipal.withOpacity(0.2),
                            blurRadius: 24,
                            spreadRadius: 2,
                          )
                        ],
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(18),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: TabuColors.rosaPrincipal,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Code Entry ────────────────────────────────────────────────────────────

  Widget _buildCodeEntry(ThemeData theme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SizedBox(height: 24),

                // Label topo
                Column(
                  children: [
                    Text(
                      'ACESSO EXCLUSIVO',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 9,
                        letterSpacing: 6,
                        color: TabuColors.subtle.withOpacity(0.7),
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: 36,
                      height: 1,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          Colors.transparent,
                          TabuColors.rosaPrincipal.withOpacity(0.5),
                          Colors.transparent,
                        ]),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 36),

                // Ícone cadeado
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, __) => Transform.scale(
                    scale: _pulse.value,
                    child: SizedBox(
                      width: 88,
                      height: 88,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(colors: [
                                TabuColors.rosaPrincipal.withOpacity(0.12),
                                TabuColors.rosaPrincipal.withOpacity(0.04),
                                Colors.transparent,
                              ]),
                            ),
                          ),
                          AnimatedBuilder(
                            animation: _bgController,
                            builder: (_, __) => Transform.rotate(
                              angle: _bgController.value * 2 * math.pi,
                              child: Container(
                                width: 76,
                                height: 76,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: TabuColors.rosaPrincipal
                                        .withOpacity(0.2),
                                    width: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          CustomPaint(
                            size: const Size(88, 88),
                            painter: _LockModernoIcon(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                // Título
                Column(
                  children: [
                    Text(
                      'CONVITE DE ACESSO',
                      style: theme.textTheme.headlineLarge?.copyWith(
                        fontSize: 20,
                        letterSpacing: 4,
                        color: TabuColors.branco,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Insira o código de 6 dígitos recebido\npara acessar o TABU Lounge.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: TabuColors.subtle,
                        fontSize: 13,
                        height: 1.7,
                        letterSpacing: 0.3,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 44),

                // Campos do código
                Column(
                  children: [
                    Text(
                      'CÓDIGO DE ACESSO',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 9,
                        letterSpacing: 4,
                        color: TabuColors.subtle,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 18),
                    AnimatedBuilder(
                      animation: _shakeAnim,
                      builder: (_, child) {
                        final offset = _hasError
                            ? math.sin(_shakeAnim.value * math.pi * 5) * 10.0
                            : 0.0;
                        return Transform.translate(
                            offset: Offset(offset, 0), child: child);
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (int i = 0; i < _codeLength; i++) ...[
                            if (i == 3)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Container(
                                  width: 6,
                                  height: 1,
                                  color: TabuColors.border,
                                ),
                              ),
                            GestureDetector(
                              onTap: () => _tapBox(i),
                              child: _buildDigitBox(i, theme),
                            ),
                            if (i < _codeLength - 1 && i != 2)
                              const SizedBox(width: 10),
                          ],
                        ],
                      ),
                    ),
                    // Mensagem de erro
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: _hasError
                          ? Padding(
                              key: const ValueKey('error'),
                              padding: const EdgeInsets.only(top: 18),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 10),
                                decoration: BoxDecoration(
                                  color: TabuColors.rosaPrincipal
                                      .withOpacity(0.08),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: TabuColors.rosaPrincipal
                                        .withOpacity(0.3),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.error_outline,
                                        color: TabuColors.rosaPrincipal,
                                        size: 14),
                                    const SizedBox(width: 8),
                                    Text(
                                      _errorMsg,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: TabuColors.rosaPrincipal,
                                        fontSize: 12,
                                        letterSpacing: 0.5,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : const SizedBox(
                              key: ValueKey('no-error'), height: 18),
                    ),
                  ],
                ),

                const SizedBox(height: 36),

                // Botões
                Column(
                  children: [
                    _ActionButton(
                      label: 'JÁ TENHO ACESSO',
                      enabled: true,
                      isPrimary: false,
                      onTap: () {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                              builder: (_) => const LoginScreen(
                                  showRegister:
                                      false)), // ← Adicione showRegister: false
                        );
                      },
                    ),
                  ],
                ),

                const SizedBox(height: 28),

                // Info strip
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: TabuColors.bgCard.withOpacity(0.3),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: TabuColors.border.withOpacity(0.4), width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.info_outline,
                          color: TabuColors.subtle, size: 13),
                      const SizedBox(width: 8),
                      Text(
                        'Código enviado via WhatsApp ou e-mail',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: TabuColors.subtle,
                          fontSize: 11,
                          letterSpacing: 0.3,
                          fontWeight: FontWeight.w300,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Solicitar código
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const RequestInviteScreen()));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(
                          color: TabuColors.rosaPrincipal.withOpacity(0.22),
                          width: 1),
                      borderRadius: BorderRadius.circular(8),
                      color: TabuColors.rosaPrincipal.withOpacity(0.03),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'SOLICITAR CÓDIGO',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            letterSpacing: 3,
                            color: TabuColors.rosaPrincipal,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.arrow_forward_ios,
                            size: 10, color: TabuColors.rosaPrincipal),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 40),

                // Footer
                Column(
                  children: [
                    Container(
                        width: 30,
                        height: 0.5,
                        color: TabuColors.subtle.withOpacity(0.3)),
                    const SizedBox(height: 12),
                    Text(
                      'TABU BAR & LOUNGE',
                      style: theme.textTheme.labelSmall?.copyWith(
                        letterSpacing: 6,
                        color: TabuColors.subtle.withOpacity(0.4),
                        fontSize: 7,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Digit Box (div puro, sem TextField) ───────────────────────────────────

  Widget _buildDigitBox(int index, ThemeData theme) {
    final isFocused = _activeIndex == index && !_hasError;
    final hasValue = _digits[index].isNotEmpty;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 46,
      height: 56,
      decoration: BoxDecoration(
        color: _hasError
            ? TabuColors.rosaPrincipal.withOpacity(0.13)
            : hasValue
                ? TabuColors.rosaPrincipal.withOpacity(0.07)
                : isFocused
                    ? TabuColors.rosaPrincipal.withOpacity(0.08)
                    : const Color(0x08FFFFFF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _hasError
              ? TabuColors.rosaPrincipal.withOpacity(0.9)
              : isFocused
                  ? TabuColors.rosaPrincipal
                  : hasValue
                      ? TabuColors.rosaPrincipal.withOpacity(0.5)
                      : TabuColors.border,
          width: isFocused ? 1.5 : 1,
        ),
        boxShadow: isFocused
            ? [
                BoxShadow(
                  color: TabuColors.rosaPrincipal.withOpacity(0.3),
                  blurRadius: 20,
                  spreadRadius: 2,
                )
              ]
            : hasValue && !_hasError
                ? [
                    BoxShadow(
                      color: TabuColors.rosaPrincipal.withOpacity(0.15),
                      blurRadius: 12,
                      spreadRadius: 1,
                    )
                  ]
                : [],
      ),
      child: Center(
        child: hasValue
            ? Text(
                _digits[index],
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1,
                  color:
                      _hasError ? TabuColors.rosaPrincipal : TabuColors.branco,
                ),
              )
            : isFocused
                // Cursor piscante no box ativo vazio
                ? AnimatedBuilder(
                    animation: _cursorAnim,
                    builder: (_, __) => Opacity(
                      opacity: _cursorAnim.value,
                      child: Container(
                        width: 1.5,
                        height: 24,
                        color: TabuColors.rosaPrincipal,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
      ),
    );
  }

  // ── Success State ─────────────────────────────────────────────────────────

  Widget _buildSuccessState(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Spacer(flex: 2),
          FadeTransition(
            opacity: _successFade,
            child: ScaleTransition(
              scale: _successScale,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    TabuColors.rosaPrincipal.withOpacity(0.18),
                    TabuColors.rosaPrincipal.withOpacity(0.05),
                    Colors.transparent,
                  ]),
                ),
                child: CustomPaint(painter: _SuccessModernoIcon()),
              ),
            ),
          ),
          const SizedBox(height: 36),
          FadeTransition(
            opacity: _successFade,
            child: Column(
              children: [
                Text(
                  'ACESSO LIBERADO',
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontSize: 24,
                    letterSpacing: 5,
                    color: TabuColors.branco,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  width: 60,
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      Colors.transparent,
                      TabuColors.rosaPrincipal,
                      Colors.transparent,
                    ]),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FadeTransition(
            opacity: _successFade,
            child: Text(
              'Bem-vindo ao TABU Lounge.\nSua experiência exclusiva começa agora.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: TabuColors.subtle,
                fontSize: 14,
                height: 1.8,
                letterSpacing: 0.3,
                fontWeight: FontWeight.w300,
              ),
            ),
          ),
          const Spacer(flex: 2),
          FadeTransition(
            opacity: _successFade,
            child: _ActionButton(
              label: 'IDENTIFICAR-SE',
              enabled: true,
              isPrimary: true,
              onTap: () {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                      builder: (_) => const LoginScreen(
                          showRegister:
                              true)), // ← Adicione showRegister: false
                );
              },
            ),
          ),
          const Spacer(),
          FadeTransition(
            opacity: _successFade,
            child: Column(
              children: [
                Container(
                    width: 30,
                    height: 0.5,
                    color: TabuColors.subtle.withOpacity(0.3)),
                const SizedBox(height: 12),
                Text(
                  'TABU BAR & LOUNGE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 6,
                    color: TabuColors.subtle.withOpacity(0.4),
                    fontSize: 7,
                    fontWeight: FontWeight.w300,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

// ─── Botão de ação ────────────────────────────────────────────────────────────
class _ActionButton extends StatefulWidget {
  final String label;
  final bool enabled;
  final bool isPrimary;
  final VoidCallback onTap;

  const _ActionButton({
    required this.label,
    required this.enabled,
    required this.isPrimary,
    required this.onTap,
  });

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Cores do botão primário desabilitado: superfície sutil, sem rosa
    final disabledBg = const Color(0x0DFFFFFF); // ~5% branco
    final disabledBorder = const Color(0x14FFFFFF); // ~8% branco

    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              widget.onTap();
            }
          : null,
      onTapCancel:
          widget.enabled ? () => setState(() => _pressed = false) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: double.infinity,
        height: 52,
        transform: Matrix4.identity()..scale(_pressed ? 0.98 : 1.0),
        transformAlignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          // Primário habilitado: gradiente rosa
          gradient: widget.isPrimary && widget.enabled
              ? LinearGradient(
                  colors: _pressed
                      ? [TabuColors.rosaDeep, TabuColors.rosaPrincipal]
                      : [TabuColors.rosaPrincipal, TabuColors.rosaClaro],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                )
              : null,
          // Primário desabilitado ou secundário: cor sólida
          color: widget.isPrimary
              ? (widget.enabled ? null : disabledBg)
              : const Color(0x08FFFFFF),
          border: Border.all(
            color: widget.isPrimary
                ? (widget.enabled ? Colors.transparent : disabledBorder)
                : const Color(0x1AFFFFFF), // ~10% branco
            width: 1,
          ),
          boxShadow: widget.isPrimary && widget.enabled && !_pressed
              ? [
                  BoxShadow(
                    color: TabuColors.rosaPrincipal.withOpacity(0.35),
                    blurRadius: 28,
                    spreadRadius: 2,
                    offset: const Offset(0, 8),
                  ),
                ]
              : [],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Shimmer só no primário habilitado
            if (widget.isPrimary && widget.enabled)
              AnimatedBuilder(
                animation: _shimmer,
                builder: (_, __) => ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: CustomPaint(
                    painter: _ShimmerModernoPainter(
                      progress: _shimmer.value,
                      color: Colors.white.withOpacity(0.15),
                    ),
                    size: const Size(double.infinity, 52),
                  ),
                ),
              ),
            Text(
              widget.label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontSize: 12,
                letterSpacing: 4,
                fontWeight: FontWeight.w700,
                color: widget.isPrimary
                    ? (widget.enabled ? TabuColors.bg : TabuColors.subtle)
                    : TabuColors.dim,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Painters ────────────────────────────────────────────────────────────────

class _LockModernoIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final paint = Paint()
      ..color = TabuColors.rosaPrincipal
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Arco
    canvas.drawArc(
      Rect.fromCenter(center: Offset(cx, cy - 2), width: 20, height: 18),
      math.pi,
      math.pi,
      false,
      paint,
    );
    // Corpo
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, cy + 9), width: 28, height: 20),
      const Radius.circular(4),
    );
    canvas.drawRRect(bodyRect, paint);
    // Ponto
    canvas.drawCircle(
        Offset(cx, cy + 9),
        3.5,
        Paint()
          ..color = TabuColors.rosaPrincipal
          ..style = PaintingStyle.fill);
    // Glow
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..color = TabuColors.rosaPrincipal.withOpacity(0.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
  }

  @override
  bool shouldRepaint(_LockModernoIcon old) => false;
}

class _SuccessModernoIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;

    canvas.drawCircle(
        Offset(cx, cy),
        cx * 0.7,
        Paint()
          ..color = TabuColors.rosaPrincipal.withOpacity(0.2)
          ..style = PaintingStyle.fill);
    canvas.drawCircle(
        Offset(cx, cy),
        cx * 0.7,
        Paint()
          ..color = TabuColors.rosaPrincipal
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawCircle(
        Offset(cx, cy),
        cx * 0.7,
        Paint()
          ..color = TabuColors.branco.withOpacity(0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);

    final check = Path()
      ..moveTo(cx - 20, cy)
      ..lineTo(cx - 6, cy + 16)
      ..lineTo(cx + 20, cy - 18);

    canvas.drawPath(
        check,
        Paint()
          ..color = TabuColors.rosaPrincipal.withOpacity(0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    canvas.drawPath(
        check,
        Paint()
          ..color = TabuColors.branco
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_SuccessModernoIcon old) => false;
}

class _ShimmerModernoPainter extends CustomPainter {
  final double progress;
  final Color color;
  const _ShimmerModernoPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width * (progress * 1.8 - 0.4);
    canvas.drawRect(
      Rect.fromLTWH(x - 80, 0, 160, size.height),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            color.withOpacity(0.3),
            color,
            color.withOpacity(0.3),
            Colors.transparent,
          ],
          stops: const [0.0, 0.3, 0.5, 0.7, 1.0],
          transform: GradientRotation(math.pi / 6),
        ).createShader(Rect.fromLTWH(x - 80, 0, 160, size.height)),
    );
  }

  @override
  bool shouldRepaint(_ShimmerModernoPainter old) => old.progress != progress;
}

class _FundoModernoPainter extends CustomPainter {
  final double progress;
  const _FundoModernoPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = TabuColors.bg);

    final neonRadius = size.width * (0.9 + progress * 0.2);
    canvas.drawCircle(
      Offset(size.width * 0.5, -size.height * 0.1),
      neonRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            TabuColors.rosaPrincipal.withOpacity(0.15 - progress * 0.04),
            TabuColors.rosaDeep.withOpacity(0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Rect.fromCircle(
          center: Offset(size.width * 0.5, -size.height * 0.1),
          radius: neonRadius,
        )),
    );

    final sombraRadius = size.width * (0.6 + (1 - progress) * 0.15);
    canvas.drawCircle(
      Offset(size.width * 1.15, size.height * 0.9),
      sombraRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [TabuColors.bgAlt.withOpacity(0.8), Colors.transparent],
        ).createShader(Rect.fromCircle(
          center: Offset(size.width * 1.15, size.height * 0.9),
          radius: sombraRadius,
        )),
    );

    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, -0.3),
          radius: 0.7,
          colors: [
            TabuColors.rosaDeep.withOpacity(0.12 + progress * 0.05),
            TabuColors.rosaPrincipal.withOpacity(0.05),
            Colors.transparent,
          ],
          stops: const [0.0, 0.4, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
  }

  @override
  bool shouldRepaint(_FundoModernoPainter old) => old.progress != progress;
}
