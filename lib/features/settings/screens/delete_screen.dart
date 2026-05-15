// lib/screens/screens_home/perfil_screen/perfil/improved_delete_account_sheet.dart

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:tabuapp/core/theme/tabu_theme.dart';
import 'package:tabuapp/features/settings/controllers/delete_controller.dart';
import 'package:tabuapp/screens/screens_auth/acess_code_screen/acess_code_screen.dart';

class ImprovedDeleteAccountSheet extends StatefulWidget {
  final String userName;

  const ImprovedDeleteAccountSheet({
    super.key,
    required this.userName,
  });

  @override
  State<ImprovedDeleteAccountSheet> createState() => _ImprovedDeleteAccountSheetState();
}

class _ImprovedDeleteAccountSheetState extends State<ImprovedDeleteAccountSheet>
    with TickerProviderStateMixin {
  late final DeleteController _controller;

  int _currentStep = 0;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  late AnimationController _transitionController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  final List<String> _warnings = [
    'Todos os seus posts serão deletados permanentemente',
    'Suas conexões e amizades serão removidas',
    'Seu histórico de atividades será apagado',
    'Esta ação não pode ser desfeita',
  ];

  @override
  void initState() {
    super.initState();

    _controller = Get.put(DeleteController());

    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.3, end: 0.6).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _transitionController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _transitionController,
      curve: Curves.easeIn,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.05, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _transitionController,
      curve: Curves.easeOut,
    ));

    _transitionController.forward();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _transitionController.dispose();
    Get.delete<DeleteController>();
    super.dispose();
  }

  // ── Navegação entre steps ─────────────────────────────────────────────────

  void _nextStep() {
    if (_currentStep < 2) {
      _transitionController.reverse().then((_) {
        if (mounted) {
          setState(() => _currentStep++);
          _transitionController.forward();
        }
      });
    }
  }

  void _previousStep() {
    if (_currentStep > 0) {
      _transitionController.reverse().then((_) {
        if (mounted) {
          setState(() => _currentStep--);
          _controller.reset();
          _transitionController.forward();
        }
      });
    }
  }

  // ── Ação principal ────────────────────────────────────────────────────────

  Future<void> _handleDelete() async {
    print('[DeleteSheet] Iniciando processo de exclusão...');

    final ok = await _controller.confirmDelete();
    print('[DeleteSheet] confirmDelete retornou: $ok');

    if (!ok) {
      // Erro recuperável — mantém o sheet aberto com a mensagem de erro
      return;
    }

    // Captura o Navigator raiz ANTES de qualquer await ou pop,
    // enquanto o context ainda é válido e montado.
    // rootNavigator: true garante que pegamos o Navigator do MaterialApp,
    // acima do BottomSheet e de qualquer rota aninhada.
    final rootNav = Navigator.of(context, rootNavigator: true);

    print('[DeleteSheet] Fechando sheet e navegando para AccessCodeScreen...');

    // Remove TODA a pilha de rotas e coloca AccessCodeScreen como raiz.
    // pushAndRemoveUntil com (route) => false limpa tudo — equivale ao
    // Get.offAll() mas funciona corretamente com MaterialApp puro.
    rootNav.pushAndRemoveUntil(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const AccessCodeScreen(),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 500),
      ),
      (route) => false,
    );

    print('[DeleteSheet] Navegação concluída');
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  BUILD
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final isLoading = _controller.isLoading;

      return LayoutBuilder(
        builder: (context, constraints) {
          return Container(
            height: constraints.maxHeight * 0.85,
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: TabuColors.bgAlt,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: TabuColors.border, width: 0.8),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  _buildHandle(),
                  _buildHeader(isLoading),
                  Expanded(
                    child: isLoading
                        ? _buildDeletingState()
                        : FadeTransition(
                            opacity: _fadeAnimation,
                            child: SlideTransition(
                              position: _slideAnimation,
                              child: _buildStepContent(),
                            ),
                          ),
                  ),
                  _buildFooter(isLoading),
                ],
              ),
            ),
          );
        },
      );
    });
  }

  Widget _buildHandle() {
    return Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: TabuColors.border.withOpacity(0.5),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  Widget _buildHeader(bool isLoading) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, _) {
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE85D5D).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFFE85D5D).withOpacity(_pulseAnimation.value),
                  ),
                ),
                child: const Icon(Icons.warning_rounded, color: Color(0xFFE85D5D), size: 20),
              );
            },
          ),
          const SizedBox(width: 16),
          const Expanded(
            child: Text(
              'EXCLUIR CONTA',
              style: TextStyle(
                fontFamily: TabuTypography.displayFont,
                fontSize: 14,
                letterSpacing: 2,
                color: Color(0xFFE85D5D),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            onPressed: isLoading ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.close, color: TabuColors.subtle),
          ),
        ],
      ),
    );
  }

  Widget _buildStepContent() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          _buildStepIndicator(),
          const SizedBox(height: 32),
          if (_currentStep == 0) _buildWarningStep(),
          if (_currentStep == 1) _buildConsequencesStep(),
          if (_currentStep == 2) _buildConfirmationStep(),
        ],
      ),
    );
  }

  Widget _buildStepIndicator() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(3, (index) {
        final active = index <= _currentStep;
        return Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? const Color(0xFFE85D5D) : TabuColors.bgCard,
                border: Border.all(
                  color: active ? const Color(0xFFE85D5D) : TabuColors.border,
                ),
              ),
              child: Center(
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: active ? Colors.white : TabuColors.subtle,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            if (index < 2)
              Container(
                width: 30,
                height: 2,
                color: index < _currentStep
                    ? const Color(0xFFE85D5D)
                    : TabuColors.border,
              ),
          ],
        );
      }),
    );
  }

  Widget _buildWarningStep() {
    return Column(
      children: [
        const Text(
          'Ação Irreversível',
          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          'Você está prestes a excluir a conta de ${widget.userName}.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: TabuColors.subtle, fontSize: 14),
        ),
        const SizedBox(height: 24),
        ..._warnings.map((w) => _buildInfoItem(w, Icons.error_outline)),
      ],
    );
  }

  Widget _buildConsequencesStep() {
    return Column(
      children: [
        const Text(
          'O que será removido?',
          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 24),
        ..._warnings.map((w) => _buildInfoItem(w, Icons.remove_circle_outline)),
      ],
    );
  }

  Widget _buildConfirmationStep() {
    return Obx(() {
      final canDelete = _controller.canDelete.value;
      final obscure   = _controller.obscurePass.value;
      final hasError  = _controller.hasError;
      final errorMsg  = _controller.errorMessage.value;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Align(
            alignment: Alignment.center,
            child: Text(
              'Confirmação Final',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 12),
          const Align(
            alignment: Alignment.center,
            child: Text(
              'Digite sua senha para confirmar a exclusão:',
              textAlign: TextAlign.center,
              style: TextStyle(color: TabuColors.subtle, fontSize: 14),
            ),
          ),
          const SizedBox(height: 20),

          Material(
            color: Colors.transparent,
            child: Theme(
              data: Theme.of(context).copyWith(
                textSelectionTheme: const TextSelectionThemeData(
                  cursorColor: Color(0xFFE85D5D),
                  selectionColor: Color(0x44E85D5D),
                  selectionHandleColor: Color(0xFFE85D5D),
                ),
              ),
              child: TextField(
                controller: _controller.passwordController,
                obscureText: obscure,
                style: const TextStyle(color: Colors.white, letterSpacing: 1.5),
                decoration: InputDecoration(
                  hintText: '••••••••',
                  hintStyle: TextStyle(color: TabuColors.subtle.withOpacity(0.5)),
                  filled: true,
                  fillColor: TabuColors.bgCard,
                  prefixIcon: const Icon(Icons.lock_outline, color: TabuColors.subtle, size: 20),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: TabuColors.subtle,
                      size: 20,
                    ),
                    onPressed: _controller.toggleObscure,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: hasError
                          ? const Color(0xFFE85D5D)
                          : canDelete
                              ? const Color(0xFF4CAF50)
                              : TabuColors.border,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: hasError
                          ? const Color(0xFFE85D5D)
                          : canDelete
                              ? const Color(0xFF4CAF50)
                              : const Color(0xFFE85D5D),
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ),

          if (hasError) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.error_outline, color: Color(0xFFE85D5D), size: 14),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    errorMsg,
                    style: const TextStyle(color: Color(0xFFE85D5D), fontSize: 12),
                  ),
                ),
              ],
            ),
          ],

          if (canDelete && !hasError) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: const [
                Icon(Icons.check_circle_outline, color: Color(0xFF4CAF50), size: 16),
                SizedBox(width: 6),
                Text(
                  'Senha preenchida',
                  style: TextStyle(color: Color(0xFF4CAF50), fontSize: 12),
                ),
              ],
            ),
          ],
        ],
      );
    });
  }

  Widget _buildInfoItem(String text, IconData icon) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TabuColors.bgCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TabuColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFFE85D5D), size: 18),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: const TextStyle(color: TabuColors.subtle, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _buildDeletingState() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(color: Color(0xFFE85D5D)),
          SizedBox(height: 24),
          Text(
            'EXCLUINDO CONTA...',
            style: TextStyle(color: Color(0xFFE85D5D), fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 8),
          Text(
            'Aguarde, isso pode levar alguns segundos',
            style: TextStyle(color: TabuColors.subtle, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(bool isLoading) {
    if (isLoading) return const SizedBox.shrink();

    return Obx(() {
      final canDelete = _controller.canDelete.value;

      return Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            if (_currentStep > 0)
              Expanded(
                child: OutlinedButton(
                  onPressed: _previousStep,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: TabuColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('VOLTAR', style: TextStyle(color: TabuColors.subtle)),
                ),
              ),
            if (_currentStep > 0) const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: _currentStep < 2
                    ? _nextStep
                    : (canDelete ? _handleDelete : null),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _currentStep == 2 && !canDelete
                      ? TabuColors.bgCard
                      : const Color(0xFFE85D5D),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _currentStep < 2 ? 'CONTINUAR' : 'DELETAR AGORA',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}
