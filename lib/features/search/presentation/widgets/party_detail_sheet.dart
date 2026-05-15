// lib/features/search/presentation/widgets/party_detail_sheet.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tabuapp/core/theme/tabu_theme.dart';
import 'package:tabuapp/features/search/domain/entities/party_search.dart';
import 'package:tabuapp/models/party_model.dart';
import 'package:tabuapp/services/services_administrative/location_service.dart';
import 'package:tabuapp/services/services_administrative/party_service.dart';
import 'package:tabuapp/services/services_app/cached_avatar.dart';
import 'package:tabuapp/services/services_app/user_data_notifier.dart';

/// Bottom sheet completo com detalhes de uma festa nos resultados de busca.
///
/// Responsabilidade: Exibir todas as informações de uma festa, gerenciar
/// presença (interessado / confirmado) e comentários em tempo real.
///
/// Não conhece BLoC — recebe [PartySearchEntity] e callbacks de ação.
///
/// Uso:
/// ```dart
/// PartyDetailSheet.show(context, festa: entity, myUid: uid, ...);
/// ```
class PartyDetailSheet extends StatefulWidget {
  final PartySearchEntity festa;
  final String myUid;
  final bool isAdmin;

  /// Coordenadas de referência para cálculo de distância (opcional).
  final ({double latitude, double longitude})? homeCoords;

  /// Chamado após qualquer ação que altere dados (presença, comentário, exclusão).
  final VoidCallback onRefresh;

  /// Chamado ao pressionar "Editar". O chamador é responsável por abrir a tela
  /// de edição com o modelo correto (ex: PartyModel) e chamar [onRefresh] se necessário.
  /// Se null, o botão de editar não é exibido.
  final VoidCallback? onEdit;

  const PartyDetailSheet({
    super.key,
    required this.festa,
    required this.myUid,
    required this.isAdmin,
    required this.homeCoords,
    required this.onRefresh,
    this.onEdit,
  });

  // ── Factory estático ────────────────────────────────────────────────────

  /// Abre o bottom sheet a partir de qualquer contexto.
  static Future<void> show(
    BuildContext context, {
    required PartySearchEntity festa,
    required String myUid,
    bool isAdmin = false,
    ({double latitude, double longitude})? homeCoords,
    required VoidCallback onRefresh,
    VoidCallback? onEdit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PartyDetailSheet(
        festa: festa,
        myUid: myUid,
        isAdmin: isAdmin,
        homeCoords: homeCoords,
        onRefresh: onRefresh,
        onEdit: onEdit,
      ),
    );
  }

  @override
  State<PartyDetailSheet> createState() => _PartyDetailSheetState();
}

class _PartyDetailSheetState extends State<PartyDetailSheet> {
  // ── Estado de presença ──────────────────────────────────────────────────
  FestaPresenca _presenca = FestaPresenca.nenhuma;
  bool _loadingPres = false;

  // ── Estado de comentários ────────────────────────────────────────────────
  List<Map<String, dynamic>> _comentarios = [];
  bool _loadingComs = true;
  final _comCtrl = TextEditingController();
  final _comFocus = FocusNode();
  bool _enviando = false;

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _carregarPresenca();
    _carregarComentarios();
  }

  @override
  void dispose() {
    _comCtrl.dispose();
    _comFocus.dispose();
    super.dispose();
  }

  // ── Carregamento ─────────────────────────────────────────────────────────

  Future<void> _carregarPresenca() async {
    if (widget.myUid.isEmpty) return;
    final p = await PartyService.instance
        .getPresenca(widget.festa.id, widget.myUid);
    if (mounted) setState(() => _presenca = p);
  }

  Future<void> _carregarComentarios() async {
    setState(() => _loadingComs = true);
    try {
      final list =
          await PartyService.instance.fetchComentarios(widget.festa.id);
      if (mounted) {
        setState(() {
          _comentarios = list;
          _loadingComs = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingComs = false);
    }
  }

  // ── Presença ─────────────────────────────────────────────────────────────

  Future<void> _togglePresenca(FestaPresenca nova) async {
    if (_loadingPres) return;
    setState(() => _loadingPres = true);
    HapticFeedback.selectionClick();
    try {
      if (nova == _presenca) {
        await PartyService.instance
            .togglePresenca(widget.festa.id, widget.myUid, _presenca);
        if (mounted) {
          setState(() {
            _presenca = FestaPresenca.nenhuma;
            _loadingPres = false;
          });
        }
      } else {
        FestaPresenca atual = _presenca;
        while (atual != nova) {
          atual = await PartyService.instance
              .togglePresenca(widget.festa.id, widget.myUid, atual);
        }
        if (mounted) {
          setState(() {
            _presenca = nova;
            _loadingPres = false;
          });
        }
      }
      widget.onRefresh();
    } catch (_) {
      if (mounted) setState(() => _loadingPres = false);
    }
  }

  // ── Comentário ───────────────────────────────────────────────────────────

  Future<void> _enviarComentario() async {
    final texto = _comCtrl.text.trim();
    if (texto.isEmpty || _enviando) return;
    setState(() => _enviando = true);
    HapticFeedback.selectionClick();
    try {
      await PartyService.instance.addComentario(
        festaId: widget.festa.id,
        uid: widget.myUid,
        userName: UserDataNotifier.instance.name.isNotEmpty
            ? UserDataNotifier.instance.name
            : 'Usuário',
        userAvatar: UserDataNotifier.instance.avatar.isNotEmpty
            ? UserDataNotifier.instance.avatar
            : null,
        texto: texto,
      );
      _comCtrl.clear();
      FocusScope.of(context).unfocus();
      await _carregarComentarios();
      if (mounted) setState(() => _enviando = false);
    } catch (_) {
      if (mounted) setState(() => _enviando = false);
    }
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  /// Rótulo de distância formatado ou null se não disponível.
  String? get _distLabel {
    if (widget.homeCoords == null || !widget.festa.canShowDistance) return null;
    final km = LocationService.distanceKm(
      widget.homeCoords!.latitude,
      widget.homeCoords!.longitude,
      widget.festa.latitude!,
      widget.festa.longitude!,
    );
    return LocationService.formatDistance(km);
  }

  String _fd(DateTime dt) {
    const m = [
      'Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun',
      'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez'
    ];
    return '${dt.day.toString().padLeft(2, '0')} ${m[dt.month - 1]} · ${dt.year}';
  }

  String _fh(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final festa = widget.festa;
    final temBanner = festa.hasBanner;
    final podeGerenciar = (festa.creatorId == widget.myUid || widget.isAdmin)
        && widget.onEdit != null;
    final dist = _distLabel;
    // descricao é nullable na entity — normaliza para String vazia
    final descricao = festa.descricao ?? '';

    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.5,
      builder: (_, ctrl) => Container(
        decoration: const BoxDecoration(
          color: TabuColors.bgAlt,
          border: Border(
            top: BorderSide(color: TabuColors.rosaPrincipal, width: 1.5),
          ),
        ),
        child: Column(
          children: [
            // Handle de arraste
            Container(
              width: 36,
              height: 3,
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: TabuColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // ── Conteúdo scrollável ────────────────────────────────────
            Expanded(
              child: ListView(
                controller: ctrl,
                children: [
                  // Banner
                  if (temBanner)
                    SizedBox(
                      height: 200,
                      child: Image.network(
                        festa.bannerUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Container(height: 200, color: TabuColors.bgCard),
                      ),
                    ),

                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Data
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          color: TabuColors.rosaPrincipal,
                          child: Text(
                            _fd(festa.dataInicio),
                            style: const TextStyle(
                              fontFamily: TabuTypography.bodyFont,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Nome
                        Text(
                          festa.nome.toUpperCase(),
                          style: const TextStyle(
                            fontFamily: TabuTypography.displayFont,
                            fontSize: 26,
                            letterSpacing: 3,
                            color: TabuColors.branco,
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Local + distância
                        Row(
                          children: [
                            Icon(
                              festa.hasLocal
                                  ? Icons.location_on_outlined
                                  : Icons.location_off_outlined,
                              color: festa.hasLocal
                                  ? TabuColors.rosaPrincipal
                                  : TabuColors.subtle,
                              size: 13,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                festa.hasLocal
                                    ? festa.local!
                                    : 'Local não confirmado',
                                style: TextStyle(
                                  fontFamily: TabuTypography.bodyFont,
                                  fontSize: 13,
                                  fontStyle: festa.hasLocal
                                      ? FontStyle.normal
                                      : FontStyle.italic,
                                  color: festa.hasLocal
                                      ? TabuColors.rosaClaro
                                      : TabuColors.subtle,
                                ),
                              ),
                            ),
                            if (dist != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: TabuColors.rosaPrincipal
                                      .withOpacity(0.12),
                                  border: Border.all(
                                    color: TabuColors.rosaPrincipal
                                        .withOpacity(0.5),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.near_me_rounded,
                                        color: TabuColors.rosaPrincipal,
                                        size: 11),
                                    const SizedBox(width: 5),
                                    Text(
                                      dist,
                                      style: const TextStyle(
                                        fontFamily: TabuTypography.bodyFont,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1,
                                        color: TabuColors.rosaPrincipal,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),

                        // Horário
                        Row(
                          children: [
                            const Icon(Icons.schedule_outlined,
                                color: TabuColors.subtle, size: 13),
                            const SizedBox(width: 5),
                            Text(
                              '${_fh(festa.dataInicio)} – ${_fh(festa.dataFim)}',
                              style: const TextStyle(
                                fontFamily: TabuTypography.bodyFont,
                                fontSize: 12,
                                color: TabuColors.dim,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // Botões de presença
                        Row(
                          children: [
                            Expanded(
                              child: _PresenceButton(
                                icon: Icons.star_rounded,
                                label: 'INTERESSADO',
                                count: festa.interessados,
                                ativo:
                                    _presenca == FestaPresenca.interessado,
                                loading: _loadingPres,
                                color: TabuColors.rosaClaro,
                                onTap: () => _togglePresenca(
                                    FestaPresenca.interessado),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _PresenceButton(
                                icon: Icons.check_circle_rounded,
                                label: 'VOU!',
                                count: festa.confirmados,
                                ativo:
                                    _presenca == FestaPresenca.confirmado,
                                loading: _loadingPres,
                                color: const Color(0xFF4ECDC4),
                                onTap: () => _togglePresenca(
                                    FestaPresenca.confirmado),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Container(height: 0.5, color: TabuColors.border),
                        const SizedBox(height: 16),

                        // Descrição
                        if (descricao.isNotEmpty) ...[
                          const Text(
                            'SOBRE A NOITE',
                            style: TextStyle(
                              fontFamily: TabuTypography.bodyFont,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 3,
                              color: TabuColors.subtle,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            descricao,
                            style: const TextStyle(
                              fontFamily: TabuTypography.bodyFont,
                              fontSize: 14,
                              color: TabuColors.dim,
                              height: 1.6,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Container(height: 0.5, color: TabuColors.border),
                          const SizedBox(height: 16),
                        ],

                        // Criador
                        Row(
                          children: [
                            CachedAvatar(
                              uid: festa.creatorId,
                              name: festa.creatorName,
                              size: 30,
                              radius: 8,
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'CRIADO POR',
                                  style: TextStyle(
                                    fontFamily: TabuTypography.bodyFont,
                                    fontSize: 8,
                                    letterSpacing: 2,
                                    color: TabuColors.subtle,
                                  ),
                                ),
                                Text(
                                  festa.creatorName.toUpperCase(),
                                  style: const TextStyle(
                                    fontFamily: TabuTypography.bodyFont,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.5,
                                    color: TabuColors.branco,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),

                        // Controles de admin
                        if (podeGerenciar) ...[
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    Navigator.pop(context);
                                    widget.onEdit!();
                                  },
                                  child: Container(
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: TabuColors.bgCard,
                                      border: Border.all(
                                        color: TabuColors.rosaPrincipal
                                            .withOpacity(0.5),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: const [
                                        Icon(Icons.edit_rounded,
                                            color: TabuColors.rosaPrincipal,
                                            size: 14),
                                        SizedBox(width: 7),
                                        Text(
                                          'EDITAR',
                                          style: TextStyle(
                                            fontFamily:
                                                TabuTypography.bodyFont,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 2.5,
                                            color: TabuColors.rosaPrincipal,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () async {
                                    Navigator.pop(context);
                                    await PartyService.instance
                                        .deleteFesta(festa.id);
                                    widget.onRefresh();
                                  },
                                  child: Container(
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF3D0A0A),
                                      border: Border.all(
                                        color: const Color(0xFFE85D5D)
                                            .withOpacity(0.4),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: const [
                                        Icon(Icons.delete_outline_rounded,
                                            color: Color(0xFFE85D5D),
                                            size: 14),
                                        SizedBox(width: 7),
                                        Text(
                                          'EXCLUIR',
                                          style: TextStyle(
                                            fontFamily:
                                                TabuTypography.bodyFont,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 2.5,
                                            color: Color(0xFFE85D5D),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],

                        const SizedBox(height: 20),
                        Container(height: 0.5, color: TabuColors.border),
                        const SizedBox(height: 16),

                        // Seção de comentários
                        const Text(
                          'COMENTÁRIOS',
                          style: TextStyle(
                            fontFamily: TabuTypography.bodyFont,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 3,
                            color: TabuColors.rosaPrincipal,
                          ),
                        ),
                        const SizedBox(height: 14),

                        if (_loadingComs)
                          const Center(
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                color: TabuColors.rosaPrincipal,
                                strokeWidth: 1.5,
                              ),
                            ),
                          )
                        else if (_comentarios.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'Seja o primeiro a comentar',
                              style: TextStyle(
                                fontFamily: TabuTypography.bodyFont,
                                fontSize: 11,
                                color: TabuColors.subtle,
                              ),
                            ),
                          )
                        else
                          ..._comentarios
                              .map((com) => _CommentTile(data: com)),

                        const SizedBox(height: 80),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // ── Barra de comentário (fixada no fundo) ──────────────────
            Container(
              decoration: const BoxDecoration(
                color: TabuColors.bgAlt,
                border: Border(
                  top: BorderSide(color: TabuColors.border, width: 0.5),
                ),
              ),
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                MediaQuery.of(context).padding.bottom + 10,
              ),
              child: Row(
                children: [
                  CachedAvatar(
                    uid: widget.myUid,
                    name: UserDataNotifier.instance.name,
                    size: 30,
                    radius: 8,
                    isOwn: true,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: TabuColors.bgCard,
                        border: Border.all(
                            color: TabuColors.border, width: 0.8),
                      ),
                      child: TextField(
                        controller: _comCtrl,
                        focusNode: _comFocus,
                        style: const TextStyle(
                          fontFamily: TabuTypography.bodyFont,
                          fontSize: 13,
                          color: TabuColors.branco,
                        ),
                        cursorColor: TabuColors.rosaPrincipal,
                        decoration: const InputDecoration(
                          hintText: 'Comentar...',
                          border: InputBorder.none,
                          isDense: true,
                          hintStyle: TextStyle(
                            fontFamily: TabuTypography.bodyFont,
                            fontSize: 13,
                            color: TabuColors.subtle,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                        onSubmitted: (_) => _enviarComentario(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _enviando ? null : _enviarComentario,
                    child: Container(
                      width: 36,
                      height: 36,
                      color: TabuColors.rosaPrincipal,
                      child: _enviando
                          ? const Center(
                              child: SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 1.5,
                                ),
                              ),
                            )
                          : const Icon(Icons.send_rounded,
                              color: Colors.white, size: 15),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Widgets internos ─────────────────────────────────────────────────────────

/// Botão de presença (interessado / confirmado).
class _PresenceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final bool ativo;
  final bool loading;
  final Color color;
  final VoidCallback onTap;

  const _PresenceButton({
    required this.icon,
    required this.label,
    required this.count,
    required this.ativo,
    required this.loading,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: loading ? null : onTap,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: ativo ? color.withOpacity(0.15) : TabuColors.bgCard,
          border: Border.all(
            color: ativo ? color : TabuColors.border,
            width: ativo ? 1 : 0.8,
          ),
        ),
        child: loading
            ? Center(
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      color: color, strokeWidth: 1.5),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color, size: 16),
                  const SizedBox(width: 6),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: TabuTypography.bodyFont,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          color: ativo ? color : TabuColors.subtle,
                        ),
                      ),
                      Text(
                        '$count',
                        style: TextStyle(
                          fontFamily: TabuTypography.bodyFont,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ativo ? color : TabuColors.branco,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

/// Tile de um comentário.
class _CommentTile extends StatelessWidget {
  final Map<String, dynamic> data;

  const _CommentTile({required this.data});

  @override
  Widget build(BuildContext context) {
    final name = data['userName'] as String? ?? 'Usuário';
    final avatar = data['userAvatar'] as String?;
    final texto = data['texto'] as String? ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CachedAvatar(
            uid: data['uid'] as String? ?? '',
            name: name,
            size: 26,
            radius: 6,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.toUpperCase(),
                  style: const TextStyle(
                    fontFamily: TabuTypography.bodyFont,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: TabuColors.subtle,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  texto,
                  style: const TextStyle(
                    fontFamily: TabuTypography.bodyFont,
                    fontSize: 13,
                    color: TabuColors.dim,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}