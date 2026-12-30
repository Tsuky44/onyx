import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../models/media.dart';
import '../../../services/api_client.dart';
import '../../../services/media_details_cache.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/hero/hero_living_backdrop.dart';

/// Le décor d'une idée pour ce soir : l'image large du titre, sous un zoom lent.
///
/// L'idée n'arrive qu'avec son affiche ; l'image large est dans la fiche du titre
/// ([MediaDetailsCache]), que sa page relira sans attendre. Sans image large,
/// l'affiche la remplace.
///
/// Quand l'idée change, l'image précédente reste, assombrie, jusqu'à ce que la
/// nouvelle soit décodée : le balayage ne découvre jamais un vide.
class TonightArt extends StatefulWidget {
  const TonightArt({
    super.key,
    required this.media,
    required this.apiClient,
    required this.decodeWidth,
    required this.alive,
    required this.dimmed,
  });

  final Media media;
  final ApiClient apiClient;
  final double decodeWidth;

  /// L'image grossit lentement. Une fois vrai, il le reste : l'arrêter la ferait
  /// sauter à sa taille de départ.
  final bool alive;

  /// Une recherche est en cours.
  final bool dimmed;

  @override
  State<TonightArt> createState() => _TonightArtState();
}

/// Les images d'un titre. L'adresse se choisit au moment de dessiner : une fenêtre
/// agrandie demande une image plus fine.
typedef _Scene = ({String title, String? backdrop, String? poster});

class _TonightArtState extends State<TonightArt> {
  /// Passé ce délai, l'affiche fait l'affaire, ou l'image arrive en fondu.
  static const Duration _patience = Duration(seconds: 2);

  /// Au-delà, `w1280` serait agrandi et se verrait flou : l'accordéon d'un grand
  /// écran prend l'image d'origine, comme le fond d'une fiche.
  static const double _sharpWidth = 1280;

  _Scene? _scene;
  int _turn = 0;

  String get _title => '${widget.media.type.name}-${widget.media.id}';

  @override
  void initState() {
    super.initState();
    final known = MediaDetailsCache.peek(widget.media.id);
    if (known != null) {
      _scene = _sceneWith(known.backdropUrl);
    } else {
      unawaited(_change());
    }
  }

  @override
  void didUpdateWidget(TonightArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.media.id != widget.media.id ||
        oldWidget.media.type != widget.media.type) {
      unawaited(_change());
    }
  }

  _Scene _sceneWith(String? backdrop) =>
      (title: _title, backdrop: backdrop, poster: widget.media.posterUrl);

  String? _urlOf(_Scene scene) {
    final base = widget.apiClient.baseUrl;
    final backdrop = widget.decodeWidth > _sharpWidth
        ? detailBackdropUrl(scene.backdrop, serverBaseUrl: base)
        : backdropImageUrl(scene.backdrop, serverBaseUrl: base);
    return backdrop ?? resolveHeroImageUrl(scene.poster, serverBaseUrl: base);
  }

  Future<void> _change() async {
    final turn = ++_turn;
    final id = widget.media.id;
    var backdrop = MediaDetailsCache.peek(id)?.backdropUrl;
    if (backdrop == null) {
      try {
        final details = await MediaDetailsCache.load(widget.apiClient, id)
            .timeout(_patience);
        backdrop = details.backdropUrl;
      } catch (e) {
        debugPrint('TonightArt: image large indisponible: $e');
      }
      if (!mounted || turn != _turn) return;
    }
    final scene = _sceneWith(backdrop);
    final url = _urlOf(scene);
    if (url != null && _scene != null) {
      await AppNetworkImage.precache(
        url,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        decodeWidth: widget.decodeWidth,
      ).timeout(_patience, onTimeout: () {});
      if (!mounted || turn != _turn) return;
    }
    setState(() => _scene = scene);
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    if (scene == null) return const ColoredBox(color: AppColors.surface);
    final key = ValueKey(scene.title);
    final url = _urlOf(scene);
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: AppMotion.fade(context, AppMotion.unfold),
          switchInCurve: AppMotion.curve,
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, if (current != null) current],
          ),
          // L'image qui part reste entière sous celle qui la recouvre.
          transitionBuilder: (child, animation) => _Sweep(
            animation: child.key == key ? animation : kAlwaysCompleteAnimation,
            child: child,
          ),
          child: url == null
              ? ColoredBox(key: key, color: AppColors.surfaceElevated)
              : HeroLivingBackdrop(
                  key: key,
                  frames: [HeroBackdropFrame(url)],
                  animate: widget.alive,
                  decodeWidth: widget.decodeWidth,
                ),
        ),
        // Un voile plutôt qu'une image translucide : elle demanderait un calque
        // de la taille du panneau à chaque image du fondu.
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: widget.dimmed || scene.title != _title ? 0.6 : 0,
            duration: AppMotion.fade(context),
            child: const ColoredBox(color: AppColors.background),
          ),
        ),
      ],
    );
  }
}

/// La nouvelle image recouvre l'ancienne de droite à gauche, un trait de lumière
/// devant elle. Un simple fondu sous « réduire les animations ».
class _Sweep extends StatelessWidget {
  const _Sweep({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = AppMotion.reduced(context);
    final sweep = still ? kAlwaysCompleteAnimation : animation;
    return FadeTransition(
      opacity: still ? animation : kAlwaysCompleteAnimation,
      child: CustomPaint(
        foregroundPainter: _BeamPainter(sweep),
        child: ClipRect(clipper: _SweepClipper(sweep), child: child),
      ),
    );
  }
}

class _SweepClipper extends CustomClipper<Rect> {
  _SweepClipper(this.sweep) : super(reclip: sweep);

  final Animation<double> sweep;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
      size.width * (1 - sweep.value), 0, size.width, size.height);

  @override
  bool shouldReclip(_SweepClipper oldClipper) => oldClipper.sweep != sweep;
}

class _BeamPainter extends CustomPainter {
  _BeamPainter(this.sweep) : super(repaint: sweep);

  final Animation<double> sweep;

  static const double _width = 120;

  @override
  void paint(Canvas canvas, Size size) {
    final done = sweep.value;
    if (done <= 0 || done >= 1) return;
    final edge = size.width * (1 - done);
    final beam = Rect.fromLTWH(edge - _width / 2, 0, _width, size.height);
    canvas.drawRect(
      beam,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0),
            // Il s'éteint en arrivant au bord.
            Colors.white.withValues(alpha: 0.55 * (1 - done * done)),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(beam),
    );
  }

  @override
  bool shouldRepaint(_BeamPainter oldDelegate) => oldDelegate.sweep != sweep;
}
