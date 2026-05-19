// lib/features/search/presentation/widgets/party_detail_sheet.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tabuapp/core/theme/tabu_theme.dart';
import 'package:tabuapp/features/search/domain/entities/party_search.dart';
import 'package:tabuapp/models/party_model.dart';
import 'package:tabuapp/screens/screens_home/home_screen/home/edit_party_screen.dart';
import 'package:tabuapp/services/services_administrative/location_service.dart';
import 'package:tabuapp/services/services_administrative/party_service.dart';
import 'package:tabuapp/services/services_app/cached_avatar.dart';
import 'package:tabuapp/services/services_app/user_data_notifier.dart';

/// Bottom sheet completo com detalhes de uma festa nos resultados de busca.
///
/// Idêntico ao sheet do feed em funcionalidades:
///   • Presença (interessado / confirmado / nenhum) com toggle
///   • Comentários com envio em tempo real
///   • Botões EDITAR + EXCLUIR para criador e admins (com diálogo de confirmação)
///   • Badge de distância quando coords disponíveis
///
/// Uso:
/// ```dart
/// PartyDetailSheet.show(
///   context,
///   festa:      entity,
///   myUid:      uid,
///   isAdmin:    isAdmin,
///   userData:   userData,
///   homeCoords: coords,
///   onRefresh:  () => bloc.add(const SearchRefreshRequested()),
/// );
/// ```
class PartyDetailSheet extends StatefulWidget {
  final PartySearchEntity festa;
  final String myUid;
  final bool isAdmin;
  final Map<String, dynamic> userData;

  /// Coordenadas de referência para badge de distância (opcional).
  final ({double latitude, double longitude})? homeCoords;

  /// Chamado após ação que muda dados (presença, comentário, exclusão).
  final VoidCallback onRefresh;

  const PartyDetailSheet({
    super.key,
    required this.festa,
    required this.myUid,
    required this.isAdmin,
    required this.userData,
    required this.homeCoords,
    required this.onRefresh,
  });

  // ── Factory estático ──────────────────────────────────────────────────────

  static Future<void> show(
    BuildContext context, {
    required PartySearchEntity festa,
    required String myUid,
    bool isAdmin = false,
    required Map<String, dynamic> userData,
    ({double latitude, double longitude})? homeCoords,
    required VoidCallback onRefresh,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.8),
      builder: (_) => PartyDetailSheet(
        festa: festa,
        myUid: myUid,
        isAdmin: isAdmin,
        userData: userData,
        homeCoords: homeCoords,
        onRefresh: onRefresh,
      ),
    );
  }

  @override
  State<PartyDetailSheet> createState() => _PartyDetailSheetState();
}

class _PartyDetailSheetState extends State<PartyDetailSheet> {
  // ── Presença ──────────────────────────────────────────────────────────────
  FestaPresenca _presenca = FestaPresenca.nenhuma;
  bool _loadingPres = false;

  // ── Contadores locais (atualizados otimisticamente) ───────────────────────
  late int _interessados;
  late int _confirmados;

  // ── Comentários ───────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _comentarios = [];
  bool _loadingComs = true;
  final _comCtrl = TextEditingController();
  final _comFocus = FocusNode();
  bool _enviando = false;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _interessados = widget.festa.interessados;
    _confirmados = widget.festa.confirmados;
    _carregarPresenca();
    _carregarComentarios();
  }

  @override
  void dispose() {
    _comCtrl.dispose();
    _comFocus.dispose();
    super.dispose();
  }

  // ── Carregamento ──────────────────────────────────────────────────────────

  Future<void> _carregarPresenca() async {
    if (widget.myUid.isEmpty) return;
    final p = await PartyService.instance.getPresenca(
      widget.festa.id,
      widget.myUid,
    );
    if (mounted) setState(() => _presenca = p);
  }

  Future<void> _carregarComentarios() async {
    setState(() => _loadingComs = true);
    try {
      final list = await PartyService.instance.fetchComentarios(widget.festa.id);
      if (mounted) setState(() { _comentarios = list; _loadingComs = false; });
    } catch (_) {
      if (mounted) setState(() => _loadingComs = false);
    }
  }

  // ── Presença ──────────────────────────────────────────────────────────────

  Future<void> _togglePresenca(FestaPresenca nova) async {
    if (_loadingPres) return;
    setState(() => _loadingPres = true);
    HapticFeedback.selectionClick();

    try {
      if (nova == _presenca) {
        // Clicou no mesmo botão → remove presença
        final anterior = _presenca;
        await PartyService.instance.togglePresenca(
          widget.festa.id,
          widget.myUid,
          _presenca,
        );
        if (mounted) {
          setState(() {
            // Ajuste otimista dos contadores
            if (anterior == FestaPresenca.interessado) _interessados--;
            if (anterior == FestaPresenca.confirmado) _confirmados--;
            _presenca = FestaPresenca.nenhuma;
            _loadingPres = false;
          });
        }
      } else {
        // Avança o estado até chegar em [nova]
        FestaPresenca atual = _presenca;
        while (atual != nova) {
          final anterior = atual;
          atual = await PartyService.instance.togglePresenca(
            widget.festa.id,
            widget.myUid,
            atual,
          );
          // Ajuste otimista dos contadores
          if (anterior == FestaPresenca.nenhuma && atual == FestaPresenca.interessado) {
            _interessados++;
          } else if (anterior == FestaPresenca.interessado && atual == FestaPresenca.confirmado) {
            _interessados--;
            _confirmados++;
          }
        }
        if (mounted) setState(() { _presenca = nova; _loadingPres = false; });
      }
      widget.onRefresh();
    } catch (_) {
      if (mounted) setState(() => _loadingPres = false);
    }
  }

  // ── Comentário ────────────────────────────────────────────────────────────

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

  // ── Excluir com confirmação ───────────────────────────────────────────────

  Future<void> _confirmarExclusao() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: TabuColors.bgAlt,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        title: const Text(
          'EXCLUIR FESTA',
          style: TextStyle(
            fontFamily: TabuTypography.displayFont,
            fontSize: 16,
            letterSpacing: 2,
            color: TabuColors.branco,
          ),
        ),
        content: Text(
          'Tem certeza que deseja excluir "${widget.festa.nome}"? Esta ação não pode ser desfeita.',
          style: const TextStyle(
            fontFamily: TabuTypography.bodyFont,
            fontSize: 13,
            color: TabuColors.dim,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'CANCELAR',
              style: TextStyle(
                fontFamily: TabuTypography.bodyFont,
                fontSize: 10,
                letterSpacing: 2,
                color: TabuColors.subtle,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'EXCLUIR',
              style: TextStyle(
                fontFamily: TabuTypography.bodyFont,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                color: Color(0xFFE85D5D),
              ),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    if (!mounted) return;

    Navigator.pop(context); // fecha o sheet
    await PartyService.instance.deleteFesta(widget.festa.id);
    widget.onRefresh();
  }

  // ── Editar ────────────────────────────────────────────────────────────────

  Future<void> _abrirEditar() async {
    // Converte PartySearchEntity → PartyModel para a tela de edição
    final model = PartyModel(
      id: widget.festa.id,
      creatorId: widget.festa.creatorId,
      creatorName: widget.festa.creatorName,
      nome: widget.festa.nome,
      descricao: widget.festa.descricao ?? '',
      local: widget.festa.local,
      bairro: widget.festa.bairro,
      city: widget.festa.cidade,
      state: widget.festa.estado,
      latitude: widget.festa.latitude,
      longitude: widget.festa.longitude,
      dataInicio: widget.festa.dataInicio,
      dataFim: widget.festa.dataFim,
      bannerUrl: widget.festa.bannerUrl,
      interessados: _interessados,
      confirmados: _confirmados,
      commentCount: widget.festa.commentCount,
      createdAt: widget.festa.dataInicio, // fallback — EditPartyScreen não usa createdAt
    );

    Navigator.pop(context); // fecha o sheet antes de navegar

    final ok = await Navigator.push<bool>(
      context,
      PageRouteBuilder(
        pageBuilder: (_, animation, __) =>
            EditPartyScreen(festa: model, userData: widget.userData),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 250),
      ),
    );

    if (ok == true) widget.onRefresh();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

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
    const m = ['Jan','Fev','Mar','Abr','Mai','Jun','Jul','Ago','Set','Out','Nov','Dez'];
    return '${dt.day.toString().padLeft(2, '0')} ${m[dt.month - 1]} · ${dt.year}';
  }

  String _fh(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final festa = widget.festa;
    final temBanner = festa.hasBanner;
    // Pode gerenciar se for criador OU admin — independente de callback externo
    final podeGerenciar = festa.creatorId == widget.myUid || widget.isAdmin;
    final dist = _distLabel;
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
            // Handle
            Container(
              width: 36,
              height: 3,
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: TabuColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // ── Conteúdo scrollável ───────────────────────────────────────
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

                        // ── Data ───────────────────────────────────────────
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

                        // ── Nome ───────────────────────────────────────────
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

                        // ── Local + distância ──────────────────────────────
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

                        // ── Horário ────────────────────────────────────────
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

                        // ── Botões de presença ─────────────────────────────
                        Row(
                          children: [
                            Expanded(
                              child: _PresenceButton(
                                icon: Icons.star_rounded,
                                label: 'INTERESSADO',
                                count: _interessados,
                                ativo: _presenca == FestaPresenca.interessado,
                                loading: _loadingPres,
                                color: TabuColors.rosaClaro,
                                onTap: () =>
                                    _togglePresenca(FestaPresenca.interessado),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _PresenceButton(
                                icon: Icons.check_circle_rounded,
                                label: 'VOU!',
                                count: _confirmados,
                                ativo: _presenca == FestaPresenca.confirmado,
                                loading: _loadingPres,
                                color: const Color(0xFF4ECDC4),
                                onTap: () =>
                                    _togglePresenca(FestaPresenca.confirmado),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Container(height: 0.5, color: TabuColors.border),
                        const SizedBox(height: 16),

                        // ── Descrição ──────────────────────────────────────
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

                        // ── Criador ────────────────────────────────────────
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
                            // Badge ADMIN
                            if (widget.isAdmin && festa.creatorId != widget.myUid) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: TabuColors.rosaPrincipal.withOpacity(0.12),
                                  border: Border.all(
                                    color: TabuColors.rosaPrincipal.withOpacity(0.4),
                                    width: 0.7,
                                  ),
                                ),
                                child: const Text(
                                  'ADMIN',
                                  style: TextStyle(
                                    fontFamily: TabuTypography.bodyFont,
                                    fontSize: 7,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 2,
                                    color: TabuColors.rosaPrincipal,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),

                        // ── Botões EDITAR / EXCLUIR ────────────────────────
                        if (podeGerenciar) ...[
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              // EDITAR
                              Expanded(
                                child: GestureDetector(
                                  onTap: _abrirEditar,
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
                                            fontFamily: TabuTypography.bodyFont,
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
                              // EXCLUIR
                              Expanded(
                                child: GestureDetector(
                                  onTap: _confirmarExclusao,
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
                                            color: Color(0xFFE85D5D), size: 14),
                                        SizedBox(width: 7),
                                        Text(
                                          'EXCLUIR',
                                          style: TextStyle(
                                            fontFamily: TabuTypography.bodyFont,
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

                        // ── Comentários ────────────────────────────────────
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
                          ..._comentarios.map((c) => _CommentTile(data: c)),

                        const SizedBox(height: 80),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // ── Barra de envio de comentário (fixada no fundo) ────────────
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
                        border:
                            Border.all(color: TabuColors.border, width: 0.8),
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

// ── Widgets privados ──────────────────────────────────────────────────────────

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
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 52,
        decoration: BoxDecoration(
          color: ativo ? color.withOpacity(0.15) : TabuColors.bgCard,
          border: Border.all(
            color: ativo ? color.withOpacity(0.7) : TabuColors.border,
            width: ativo ? 1.2 : 0.8,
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
                  Icon(icon, color: ativo ? color : TabuColors.subtle, size: 16),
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

/// Tile de um comentário — alinhado com o schema do Firebase:
/// { user_id, user_name, user_avatar, texto, created_at }
class _CommentTile extends StatelessWidget {
  final Map<String, dynamic> data;

  const _CommentTile({required this.data});

  String _formatTime(int? ms) {
    if (ms == null) return '';
    final diff = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (diff.inMinutes < 60) return '${diff.inMinutes}min';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return '${diff.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    // Suporta tanto 'user_name' (Firebase) quanto 'userName' (legado)
    final uid = data['user_id'] as String? ?? data['uid'] as String? ?? '';
    final name = data['user_name'] as String?
        ?? data['userName'] as String?
        ?? 'Usuário';
    final texto = data['texto'] as String? ?? '';
    final ts = data['created_at'] as int?;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CachedAvatar(uid: uid, name: name, size: 30, radius: 8),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      name.toUpperCase(),
                      style: const TextStyle(
                        fontFamily: TabuTypography.bodyFont,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: TabuColors.branco,
                      ),
                    ),
                    if (ts != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        _formatTime(ts),
                        style: const TextStyle(
                          fontFamily: TabuTypography.bodyFont,
                          fontSize: 9,
                          color: TabuColors.subtle,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  texto,
                  style: const TextStyle(
                    fontFamily: TabuTypography.bodyFont,
                    fontSize: 13,
                    color: TabuColors.dim,
                    height: 1.4,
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