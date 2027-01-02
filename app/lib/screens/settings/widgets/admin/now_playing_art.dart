import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../services/api_client.dart';
import '../../../../services/media_details_cache.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../tv/tv_mode.dart';
import '../../../../utils/poster_url.dart';
import '../../../../widgets/global/hero/hero_living_backdrop.dart';

/// L'image large du titre qui se lit, sous un zoom lent.
///
/// Une lecture en cours n'arrive qu'avec l'affiche de son titre ; l'image
/// large est dans la fiche ([MediaDetailsCache]), celle de la série pour un
/// épisode. Sans elle, l'affiche la remplace.
class NowPlayingArt extends StatefulWidget {
  const NowPlayingArt({
    super.key,
    required this.mediaId,
    required this.posterUrl,
    required this.width,
    required this.alive,
  });

  final int mediaId;
  final String posterUrl;
  final double width;

  /// La lecture avance : l'image aussi.
  final bool alive;

  @override
  State<NowPlayingArt> createState() => _NowPlayingArtState();
}

class _NowPlayingArtState extends State<NowPlayingArt> {
  String? _backdrop;

  /// La fiche a répondu, ou ne répondra pas : avant, montrer l'affiche la
  /// ferait clignoter sous l'image large.
  bool _settled = false;

  /// Une fois vrai, il le reste : arrêter le zoom ferait sauter l'image.
  late bool _alive = widget.alive;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(NowPlayingArt old) {
    super.didUpdateWidget(old);
    _alive = _alive || widget.alive;
    if (old.mediaId != widget.mediaId) _follow();
  }

  void _follow() {
    final known = MediaDetailsCache.peek(widget.mediaId);
    _backdrop = known?.backdropUrl;
    _settled = known != null;
    if (known == null) unawaited(_load(widget.mediaId));
  }

  Future<void> _load(int mediaId) async {
    String? backdrop;
    try {
      final details =
          await MediaDetailsCache.load(context.read<ApiClient>(), mediaId);
      backdrop = details.backdropUrl;
    } catch (e) {
      // L'affiche fait l'affaire ; l'erreur est déjà au journal (ApiClient).
      debugPrint('NowPlayingArt: image large indisponible: $e');
    }
    if (!mounted || mediaId != widget.mediaId) return;
    setState(() {
      _backdrop = backdrop;
      _settled = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final base = context.read<ApiClient>().baseUrl;
    final url = backdropImageUrl(_backdrop, serverBaseUrl: base) ??
        (_settled
            ? resolveHeroImageUrl(widget.posterUrl, serverBaseUrl: base)
            : null);
    if (url == null) {
      return const ColoredBox(color: AppColors.surfaceElevated);
    }
    return ExcludeSemantics(
      child: HeroLivingBackdrop(
        frames: [HeroBackdropFrame(url)],
        animate: _alive && !AppMotion.reduced(context) && !TvScope.of(context),
        decodeWidth: widget.width,
      ),
    );
  }
}
