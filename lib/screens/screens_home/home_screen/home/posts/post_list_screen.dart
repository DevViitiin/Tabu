// lib/screens/screens_home/home_screen/home/posts/post_list_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tabuapp/core/theme/tabu_theme.dart';
import 'package:tabuapp/models/post_model.dart';
import 'package:tabuapp/screens/screens_administrative/reports_screens/report_post_screen.dart/report_post_screen.dart';
import 'package:tabuapp/screens/screens_home/home_screen/home/full_screen_image.dart';
import 'package:tabuapp/screens/screens_home/home_screen/home/full_screen_video.dart';
import 'package:tabuapp/screens/screens_home/home_screen/posts/comments_screen.dart';
import 'package:tabuapp/services/services_app/cached_avatar.dart';
import 'package:tabuapp/services/services_app/follow_service.dart';
import 'package:tabuapp/services/services_app/post_service.dart';
import 'package:tabuapp/services/services_app/user_data_notifier.dart';
import 'package:tabuapp/services/services_app/video_preload_service.dart';

// ══════════════════════════════════════════════════════════════════════════════
//  POST LIST SCREEN — abre posts em formato de feed a partir de um índice
//  🔥 USA PAGEVIEW PARA SCROLL PRECISO (igual Instagram)
// ══════════════════════════════════════════════════════════════════════════════
class PostListScreen extends StatefulWidget {
  final List<PostModel> posts;
  final int initialIndex;
  final String myUid;

  const PostListScreen({
    super.key,
    required this.posts,
    required this.initialIndex,
    required this.myUid,
  });

  @override
  State<PostListScreen> createState() => _PostListScreenState();
}

class _PostListScreenState extends State<PostListScreen> {
  late PageController _pageController;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    // 🔥 Inicializa PageView exatamente no post clicado
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TabuColors.bg,
      body: Stack(children: [
        // Linha decorativa no topo
        Positioned(
          top: 0, left: 0, right: 0,
          child: Container(
            height: 1.5,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [
                Colors.transparent,
                TabuColors.rosaDeep,
                TabuColors.rosaPrincipal,
                TabuColors.rosaClaro,
                TabuColors.rosaPrincipal,
                TabuColors.rosaDeep,
                Colors.transparent,
              ]),
            ),
          ),
        ),
        SafeArea(
          child: Column(children: [
            // ── App Bar ────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 16, 4),
              child: Row(children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new,
                      color: TabuColors.dim, size: 16),
                  onPressed: () => Navigator.pop(context),
                ),
                const Text('PUBLICAÇÕES', style: TextStyle(
                  fontFamily: TabuTypography.bodyFont,
                  fontSize: 11, fontWeight: FontWeight.w700,
                  letterSpacing: 3, color: TabuColors.subtle,
                )),
                const Spacer(),
                // 🔥 Indicador de posição atual
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: TabuColors.bgCard,
                    border: Border.all(color: TabuColors.border, width: 0.6),
                  ),
                  child: Text('${_currentIndex + 1} de ${widget.posts.length}', 
                    style: const TextStyle(
                      fontFamily: TabuTypography.bodyFont,
                      fontSize: 9, fontWeight: FontWeight.w700,
                      letterSpacing: 1.5, color: TabuColors.subtle,
                    )),
                ),
              ]),
            ),
            Container(height: 0.5, color: TabuColors.border),

            // ── PageView de posts (scroll vertical igual Instagram) ────────
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                scrollDirection: Axis.vertical,
                itemCount: widget.posts.length,
                onPageChanged: (index) {
                  setState(() => _currentIndex = index);
                },
                itemBuilder: (_, index) => ProfilePostCard(
                  post: widget.posts[index],
                  myUid: widget.myUid,
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  PROFILE POST CARD — card de post completo para uso nos perfis
// ══════════════════════════════════════════════════════════════════════════════
class ProfilePostCard extends StatefulWidget {
  final PostModel post;
  final String myUid;

  const ProfilePostCard({
    super.key,
    required this.post,
    required this.myUid,
  });

  @override
  State<ProfilePostCard> createState() => _ProfilePostCardState();
}

class _ProfilePostCardState extends State<ProfilePostCard> {
  bool _liked = false;
  late int _likes;
  late int _commentCount;
  bool _loadingLike = false;
  bool _isVip = false;

  bool get _isOwnPost => widget.post.userId == widget.myUid;

  @override
  void initState() {
    super.initState();
    _likes = widget.post.likes;
    _commentCount = widget.post.commentCount;
    _checkLike();
    _checkVip();
    if (widget.post.tipo == 'video' && widget.post.mediaUrl != null) {
      VideoPreloadService.instance.preload(widget.post.id, widget.post.mediaUrl!);
    }
  }

  @override
  void dispose() {
    if (widget.post.tipo == 'video') {
      VideoPreloadService.instance.evict(widget.post.id);
    }
    super.dispose();
  }

  Future<void> _checkLike() async {
    if (widget.myUid.isEmpty) return;
    final liked =
        await PostService.instance.isLikedBy(widget.post.id, widget.myUid);
    if (mounted) setState(() => _liked = liked);
  }

  Future<void> _checkVip() async {
    if (widget.myUid.isEmpty || _isOwnPost) return;
    final vip =
        await FollowService.instance.isVip(widget.myUid, widget.post.userId);
    if (mounted) setState(() => _isVip = vip);
  }

  Future<void> _toggleLike() async {
    if (_loadingLike || widget.myUid.isEmpty) return;
    setState(() => _loadingLike = true);
    HapticFeedback.selectionClick();
    try {
      final nowLiked =
          await PostService.instance.toggleLike(widget.post.id, widget.myUid);
      if (mounted) {
        setState(() {
          _liked = nowLiked;
          _likes += nowLiked ? 1 : -1;
          _loadingLike = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingLike = false);
    }
  }

  Future<void> _abrirComentarios() async {
    HapticFeedback.selectionClick();
    final userData = {
      ...UserDataNotifier.instance.value,
      'uid': widget.myUid,
    };
    final newCount = await showCommentsSheet(
      context,
      post: widget.post,
      userData: userData,
    );
    if (newCount != null && mounted) {
      setState(() => _commentCount = newCount);
    }
  }

  void _mostrarMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: TabuColors.bgAlt,
      shape: const RoundedRectangleBorder(),
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36, height: 3,
            margin: const EdgeInsets.only(top: 12, bottom: 16),
            decoration: BoxDecoration(
                color: TabuColors.border,
                borderRadius: BorderRadius.circular(2)),
          ),
          if (_isOwnPost) ...[
            _PostMenuTileLocal(
              icon: Icons.delete_outline_rounded,
              label: 'EXCLUIR POST',
              sublabel: 'Remove permanentemente',
              danger: true,
              onTap: () {
                Navigator.pop(context);
                _confirmarDelete();
              },
            ),
            Container(height: 0.5, color: TabuColors.border),
          ],
          _PostMenuTileLocal(
            icon: Icons.flag_outlined,
            label: 'DENUNCIAR',
            sublabel: 'Reportar este conteúdo',
            onTap: () {
              Navigator.pop(context);
              showReportPostSheet(
                context,
                postId: widget.post.id,
                postOwnerId: widget.post.userId,
                postTitulo: widget.post.titulo,
              );
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  void _confirmarDelete() {
    showModalBottomSheet(
      context: context,
      backgroundColor: TabuColors.bgAlt,
      shape: const RoundedRectangleBorder(),
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36, height: 3,
            margin: const EdgeInsets.only(top: 12, bottom: 16),
            decoration: BoxDecoration(
                color: TabuColors.border,
                borderRadius: BorderRadius.circular(2)),
          ),
          const Text('EXCLUIR POST?', style: TextStyle(
            fontFamily: TabuTypography.displayFont, fontSize: 14,
            letterSpacing: 4, color: TabuColors.branco,
          )),
          const SizedBox(height: 8),
          const Text('Esta ação não pode ser desfeita.', style: TextStyle(
            fontFamily: TabuTypography.bodyFont,
            fontSize: 12, color: TabuColors.subtle,
          )),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(children: [
              Expanded(child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: TabuColors.bgCard,
                    border: Border.all(color: TabuColors.border, width: 0.8),
                  ),
                  child: const Center(child: Text('CANCELAR', style: TextStyle(
                    fontFamily: TabuTypography.bodyFont, fontSize: 11,
                    fontWeight: FontWeight.w700, letterSpacing: 2.5,
                    color: TabuColors.dim,
                  ))),
                ),
              )),
              const SizedBox(width: 12),
              Expanded(child: GestureDetector(
                onTap: () async {
                  Navigator.pop(context);
                  HapticFeedback.mediumImpact();
                  await PostService.instance.deletePost(widget.post.id);
                  // Volta para tela anterior após deletar
                  if (mounted) Navigator.pop(context);
                },
                child: Container(
                  height: 46, color: const Color(0xFFE85D5D),
                  child: const Center(child: Text('EXCLUIR', style: TextStyle(
                    fontFamily: TabuTypography.bodyFont, fontSize: 11,
                    fontWeight: FontWeight.w700, letterSpacing: 2.5,
                    color: Colors.white,
                  ))),
                ),
              )),
            ]),
          ),
          const SizedBox(height: 20),
        ]),
      ),
    );
  }

  List<Color> _gradient() {
    const p = [
      [Color(0xFF3D0018), Color(0xFF6B0030)],
      [Color(0xFF1A0030), Color(0xFF4B005A)],
      [Color(0xFF2D0010), Color(0xFF7A0028)],
      [Color(0xFF0D0020), Color(0xFF3B0050)],
      [Color(0xFF2A0012), Color(0xFFCC0044)],
    ];
    return p[widget.post.userId.codeUnits.fold(0, (a, b) => a + b) % p.length];
  }

  String _formatTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'agora';
    if (diff.inMinutes < 60) return '${diff.inMinutes}min';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return '${diff.inDays}d';
  }

  String _fmtDuration(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final gradient = _gradient();
    final isVideo = post.tipo == 'video';
    final isPhoto = post.tipo == 'foto';
    final isEmoji = post.tipo == 'emoji';
    final temMidia =
        (isPhoto && post.mediaUrl != null) ||
        (isVideo && post.mediaUrl != null) ||
        isEmoji;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
              bottom: BorderSide(color: TabuColors.border, width: 0.5))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // ── Header ─────────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(children: [
              Stack(children: [
                CachedAvatar(
                  uid: post.userId,
                  name: post.userName,
                  size: 48, radius: 12,
                  isOwn: _isOwnPost,
                  glowRing: _isOwnPost,
                ),
                if (_isVip)
                  Positioned.fill(child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: const Color(0xFFD4AF37).withOpacity(0.7),
                          width: 1.5),
                    ),
                  )),
              ]),
              const SizedBox(width: 12),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Text(post.userName, style: const TextStyle(
                      fontFamily: TabuTypography.bodyFont, fontSize: 13,
                      fontWeight: FontWeight.w700, letterSpacing: 1.5,
                      color: TabuColors.branco,
                    )),
                    if (_isOwnPost) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: TabuColors.rosaPrincipal.withOpacity(0.15),
                          border: Border.all(
                              color: TabuColors.rosaPrincipal.withOpacity(0.5),
                              width: 0.8),
                        ),
                        child: const Text('VOCÊ', style: TextStyle(
                          fontFamily: TabuTypography.bodyFont, fontSize: 7,
                          fontWeight: FontWeight.w700, letterSpacing: 1.5,
                          color: TabuColors.rosaPrincipal,
                        )),
                      ),
                    ],
                    if (isVideo) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.4),
                          border: Border.all(
                              color: TabuColors.rosaPrincipal.withOpacity(0.4),
                              width: 0.8),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: const [
                          Icon(Icons.videocam_rounded,
                              color: TabuColors.rosaPrincipal, size: 9),
                          SizedBox(width: 3),
                          Text('VÍDEO', style: TextStyle(
                            fontFamily: TabuTypography.bodyFont, fontSize: 7,
                            fontWeight: FontWeight.w700, letterSpacing: 1.5,
                            color: TabuColors.rosaPrincipal,
                          )),
                        ]),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Row(children: [
                    Text(_formatTime(post.createdAt), style: const TextStyle(
                      fontFamily: TabuTypography.bodyFont, fontSize: 10,
                      letterSpacing: 0.5, color: TabuColors.subtle,
                    )),
                    const SizedBox(width: 6),
                    Container(
                      width: 3, height: 3,
                      decoration: const BoxDecoration(
                          color: TabuColors.subtle, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    _VisibChip(visibilidade: post.visibilidade),
                  ]),
                ],
              )),
              GestureDetector(
                onTap: _mostrarMenu,
                child: const Icon(Icons.more_horiz,
                    color: TabuColors.subtle, size: 18),
              ),
            ]),
          ),

          // ── Título ─────────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Text(post.titulo, style: const TextStyle(
              fontFamily: TabuTypography.bodyFont, fontSize: 15,
              fontWeight: FontWeight.w700, letterSpacing: 0.3,
              color: TabuColors.branco, height: 1.4,
            )),
          ),

          // ── Mídia ───────────────────────────────────────────────────────────
          if (temMidia) _buildMidia(post, gradient),

          // ── Descrição ──────────────────────────────────────────────────────
          if (post.descricao != null && post.descricao!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Text(post.descricao!, style: const TextStyle(
                fontFamily: TabuTypography.bodyFont, fontSize: 14,
                letterSpacing: 0.2, color: TabuColors.branco, height: 1.5,
              )),
            ),

          if (!temMidia && (post.descricao == null || post.descricao!.isEmpty))
            const SizedBox(height: 8),

          // ── Divisor ────────────────────────────────────────────────────────
          Container(
            height: 0.5, color: TabuColors.border,
            margin: const EdgeInsets.symmetric(horizontal: 16),
          ),

          // ── Ações ──────────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(children: [
              _ActBtn(
                icon: _liked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                label: '$_likes',
                color: _liked ? TabuColors.rosaPrincipal : TabuColors.subtle,
                loading: _loadingLike,
                onTap: _toggleLike,
              ),
              _ActBtn(
                icon: Icons.chat_bubble_outline_rounded,
                label: _commentCount > 0 ? '$_commentCount' : 'COMENTAR',
                color: TabuColors.subtle,
                onTap: _abrirComentarios,
              ),
            ]),
          ),
          const SizedBox(height: 4),
        ]),
      ),
    );
  }

  Widget _buildMidia(PostModel post, List<Color> gradient) {
    // Emoji
    if (post.tipo == 'emoji' && post.emoji != null) {
      return Container(
        height: 160,
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: gradient,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          border: Border.all(color: TabuColors.border, width: 0.5),
        ),
        child: Center(
            child: Text(post.emoji!, style: const TextStyle(fontSize: 96))),
      );
    }

    // Vídeo
    if (post.tipo == 'video' && post.mediaUrl != null) {
      final isPreloaded = VideoPreloadService.instance.isReady(post.id);
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          Navigator.push(context, FullscreenVideoScreen.route(
            postId: post.id,
            videoUrl: post.mediaUrl!,
            thumbUrl: post.thumbUrl,
            userName: post.userName,
            titulo: post.titulo,
            duration: post.videoDuration,
          ));
        },
        child: Container(
          height: 260,
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          decoration: BoxDecoration(
            color: Colors.black,
            border: Border.all(color: TabuColors.borderMid, width: 0.8),
          ),
          child: Stack(fit: StackFit.expand, children: [
            post.thumbUrl != null
                ? Image.network(post.thumbUrl!, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _gradientBg(gradient))
                : _gradientBg(gradient),
            // Gradiente inferior
            Positioned(
              bottom: 0, left: 0, right: 0,
              child: Container(
                height: 100,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.black.withOpacity(0.80)
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
            ),
            // Botão play
            Center(child: Container(
              width: 62, height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withOpacity(0.55),
                border: Border.all(
                    color: TabuColors.rosaPrincipal, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: TabuColors.glow.withOpacity(0.35),
                    blurRadius: 20, spreadRadius: 1,
                  )
                ],
              ),
              child: const Icon(Icons.play_arrow_rounded,
                  color: Colors.white, size: 32),
            )),
            // Badge preloaded
            if (isPreloaded)
              Positioned(
                bottom: 10, right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A6B3A).withOpacity(0.9),
                    border: Border.all(
                        color: const Color(0xFF4ECDC4).withOpacity(0.6),
                        width: 0.8),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: const [
                    Icon(Icons.bolt_rounded,
                        color: Color(0xFF4ECDC4), size: 9),
                  ]),
                ),
              ),
            // Duração
            if (post.videoDuration != null)
              Positioned(
                bottom: 10, left: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.7),
                    border: Border.all(
                        color: TabuColors.rosaPrincipal.withOpacity(0.5),
                        width: 0.8),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.play_circle_outline_rounded,
                        color: TabuColors.rosaPrincipal, size: 10),
                    const SizedBox(width: 4),
                    Text(_fmtDuration(post.videoDuration!),
                        style: const TextStyle(
                          fontFamily: TabuTypography.bodyFont,
                          fontSize: 10, fontWeight: FontWeight.w700,
                          letterSpacing: 1, color: Colors.white,
                        )),
                  ]),
                ),
              ),
          ]),
        ),
      );
    }

    // Foto
    if (post.mediaUrl != null) {
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          Navigator.push(context, FullscreenImageScreen.route(
            imageUrl: post.mediaUrl!,
            userName: post.userName,
            titulo: post.titulo,
          ));
        },
        child: Container(
          height: 220,
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          decoration: BoxDecoration(
            color: TabuColors.bgCard,
            border: Border.all(color: TabuColors.border, width: 0.5),
          ),
          child: Stack(fit: StackFit.expand, children: [
            Image.network(
              post.mediaUrl!, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight),
                ),
                child: const Center(child: Icon(Icons.broken_image_outlined,
                    color: TabuColors.subtle, size: 36)),
              ),
            ),
            Positioned(
              top: 10, right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.5),
                  border: Border.all(
                      color: Colors.white.withOpacity(0.12), width: 0.5),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: const [
                  Icon(Icons.fullscreen_rounded,
                      color: Colors.white54, size: 10),
                  SizedBox(width: 3),
                  Text('TELA CHEIA', style: TextStyle(
                    fontFamily: TabuTypography.bodyFont, fontSize: 7,
                    letterSpacing: 1.5, color: Colors.white54,
                  )),
                ]),
              ),
            ),
          ]),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _gradientBg(List<Color> gradient) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
          colors: gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight),
    ),
    child: const Center(child: Icon(Icons.play_circle_outline_rounded,
        color: Colors.white24, size: 56)),
  );
}

// ══════════════════════════════════════════════════════════════════════════════
//  WIDGETS LOCAIS
// ══════════════════════════════════════════════════════════════════════════════

class _VisibChip extends StatelessWidget {
  final String visibilidade;
  const _VisibChip({required this.visibilidade});

  @override
  Widget build(BuildContext context) {
    IconData icon;
    switch (visibilidade) {
      case 'seguidores':
        icon = Icons.people_outline_rounded;
        break;
      case 'vip':
        icon = Icons.star_border_rounded;
        break;
      default:
        icon = Icons.public_rounded;
    }
    return Icon(icon, color: TabuColors.subtle, size: 10);
  }
}

class _ActBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool loading;

  const _ActBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: loading ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          loading
              ? SizedBox(
                  width: 16, height: 16,
                  child: CircularProgressIndicator(
                      color: color, strokeWidth: 1.5))
              : Icon(icon, color: color, size: 17),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(
            fontFamily: TabuTypography.bodyFont, fontSize: 10,
            fontWeight: FontWeight.w600, letterSpacing: 1.5, color: color,
          )),
        ]),
      ),
    ),
  );
}

class _PostMenuTileLocal extends StatelessWidget {
  final IconData icon;
  final String label, sublabel;
  final bool danger;
  final VoidCallback onTap;

  const _PostMenuTileLocal({
    required this.icon,
    required this.label,
    required this.sublabel,
    required this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFE85D5D) : TabuColors.branco;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(children: [
          Container(
            width: 38, height: 38,
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              border: Border.all(
                  color: color.withOpacity(0.3), width: 0.8),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 14),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(
              fontFamily: TabuTypography.bodyFont, fontSize: 13,
              fontWeight: FontWeight.w700, letterSpacing: 2, color: color,
            )),
            Text(sublabel, style: const TextStyle(
              fontFamily: TabuTypography.bodyFont, fontSize: 10,
              letterSpacing: 0.5, color: TabuColors.subtle,
            )),
          ]),
        ]),
      ),
    );
  }
}