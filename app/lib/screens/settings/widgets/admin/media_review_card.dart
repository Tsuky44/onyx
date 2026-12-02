import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../media_review_screen.dart';
import '../media_thumb.dart';
import '../settings_ui.dart';

/// Les médias à vérifier, sur la page même de la bibliothèque : combien il y
/// en a et les premiers de la file, au lieu d'une ligne qu'il fallait ouvrir
/// pour savoir s'il y avait quelque chose dedans. Corriger une fiche se fait
/// toujours dans [MediaReviewScreen], qui porte la recherche TMDB.
class MediaReviewCard extends StatefulWidget {
  const MediaReviewCard({super.key});

  /// Les premiers de la file : de quoi voir de quoi il s'agit sans faire de la
  /// carte une deuxième page.
  static const int preview = 5;

  @override
  State<MediaReviewCard> createState() => _MediaReviewCardState();
}

class _MediaReviewCardState extends State<MediaReviewCard> {
  List<Media>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await context.read<ApiClient>().getMediaReviewQueue();
      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = settingsErrorText(
          e, tr('Impossible de charger les médias à vérifier.')));
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MediaReviewScreen()),
    );
    // Ce qui a été corrigé là-bas quitte la file.
    if (mounted) _load();
  }

  static bool _unidentified(Media item) => (item.tmdbId ?? 0) <= 0;

  static String? _fileName(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    return path.split(RegExp(r'[\\/]+')).last;
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final count = items?.length ?? 0;
    return SettingsGroup(
      icon: Icons.fact_check_outlined,
      title: tr('Médias à vérifier'),
      subtitle: items == null
          ? null
          : count == 0
              ? tr('Tout le catalogue est identifié.')
              : trPlural(count, '{0} fiche mal identifiée ou incomplète',
                  '{0} fiches mal identifiées ou incomplètes'),
      trailing: count == 0
          ? null
          : TextButton(onPressed: _open, child: Text(tr('Tout vérifier'))),
      children: [
        if (_error != null)
          SettingsBanner(_error!, tone: BannerTone.error)
        else if (items == null)
          const SettingsLoading()
        else
          for (final item in items.take(MediaReviewCard.preview))
            SettingsTile(
              leading: MediaThumb(
                posterUrl: item.posterUrl ?? '',
                width: 30,
                isShow: item.type == MediaType.show,
              ),
              title: item.title,
              subtitle: _fileName(item.filePath) ?? '',
              trailing: SettingsPill(
                _unidentified(item)
                    ? tr('Non identifié')
                    : tr('Métadonnées manquantes'),
                color:
                    _unidentified(item) ? AppColors.error : AppColors.warning,
              ),
              onTap: _open,
            ),
      ],
    );
  }
}
