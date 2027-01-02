import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/api_client.dart';
import '../../../../services/media_details_cache.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../utils/poster_url.dart';
import '../../../../widgets/global/app_network_image.dart';

/// L'image large d'une lecture : la vignette de l'épisode, sinon le fond du
/// titre, sinon son affiche recadrée.
///
/// L'historique ne porte pas le fond : il se lit dans la fiche du titre, que
/// [MediaDetailsCache] garde. Ouvrir la série depuis l'historique la trouve
/// alors déjà chargée.
class HistoryArt extends StatefulWidget {
  const HistoryArt(this.entry, {super.key, this.large = false});

  final PlaybackHistoryEntry entry;

  /// L'image de la fiche plutôt que la vignette d'une ligne.
  final bool large;

  @override
  State<HistoryArt> createState() => _HistoryArtState();
}

class _HistoryArtState extends State<HistoryArt> {
  String? _backdrop;
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(HistoryArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.titleId != widget.entry.titleId ||
        oldWidget.entry.stillUrl != widget.entry.stillUrl) {
      _resolve();
    }
  }

  void _resolve() {
    _backdrop = null;
    _waiting = false;
    final id = widget.entry.titleId;
    if (widget.entry.stillUrl.isNotEmpty || id <= 0) return;
    final known = MediaDetailsCache.peek(id);
    if (known != null) {
      _backdrop = known.backdropUrl;
      return;
    }
    _waiting = true;
    _load(id);
  }

  Future<void> _load(int id) async {
    MediaDetails? details;
    try {
      details = await MediaDetailsCache.load(context.read<ApiClient>(), id);
    } catch (_) {
      // Sans la fiche, l'affiche que porte l'historique fait l'affaire.
    }
    if (!mounted || widget.entry.titleId != id) return;
    setState(() {
      _waiting = false;
      _backdrop = details?.backdropUrl;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final base = context.read<ApiClient>().baseUrl;
    final backdrop = _backdrop;
    final wide = entry.stillUrl.isNotEmpty
        ? entry.stillUrl
        : backdrop != null && backdrop.isNotEmpty
            ? backdrop
            : null;
    final source = wide ?? (_waiting ? null : entry.posterUrl);
    final url = widget.large
        ? backdropImageUrl(source, serverBaseUrl: base)
        : cardPosterUrl(source, serverBaseUrl: base);
    final empty = ColoredBox(
      color: AppColors.surfaceElevated,
      child: _waiting
          ? null
          : Center(
              child: Icon(
                entry.isEpisode ? AppIcons.series : AppIcons.movie,
                size: widget.large ? 40 : 20,
                color: AppColors.textMuted,
              ),
            ),
    );
    if (url == null) return SizedBox.expand(child: empty);
    return SizedBox.expand(
      child: AppNetworkImage(
        url: url,
        fit: BoxFit.cover,
        // Une affiche recadrée en large : le haut, où sont les visages.
        alignment: wide == null ? const Alignment(0, -0.5) : Alignment.center,
        errorWidget: empty,
      ),
    );
  }
}
