import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../services/download_manager.dart';
import '../../../services/download_preferences.dart';
import '../../../services/network_status.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/app_platform.dart';
import '../../../utils/format.dart';
import '../widgets/image_cache_group.dart';
import '../widgets/settings_ui.dart';
import '../../../l10n/tr.dart';

/// Ce que l'appareil rapatrie, et sur quel réseau il a le droit de le faire.
///
/// Des réglages d'appareil, comme le profil de lecture (ADR-0004) : c'est ce
/// téléphone-ci qui a un forfait et ce disque-là qui se remplit, pas le compte.
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final preferences = context.watch<DownloadPreferences>();
    final downloads = context.watch<DownloadManager>();
    final network = context.watch<NetworkStatus>();

    return SettingsPage(
      title: tr('Téléchargements et stockage'),
      description: AppPlatform.isTvOS
          ? tr('Ce que cet appareil garde pour s’afficher plus vite. Cela '
              'ne change rien sur vos autres appareils.')
          : tr('Ce que cet appareil garde hors ligne, et quand il a le droit '
              'de l’aller chercher.'),
      maxWidth: SettingsPage.cardsMaxWidth,
      children: [
        // Une Apple TV n'a pas de dossier privé où garder un film : seul le
        // cache des images y reste à gérer.
        if (AppPlatform.isTvOS)
          const ImageCacheGroup()
        else ...[
          _OfflineSummary(
            count: downloads.downloads.length,
            bytes: downloads.totalBytesOnDisk,
            onDeleteWatched: () => _deleteWatched(context),
          ),
          SettingsCardRow(children: [
            SettingsGroup(
              icon: Icons.fast_forward_outlined,
              title: tr('Épisodes suivants'),
              subtitle: tr('Après un premier téléchargement'),
              footer: switch (preferences.mode) {
                AutoDownloadMode.keepAhead =>
                  tr('Chaque épisode terminé libère une place, et la place se '
                      'remplit avec le suivant.'),
                AutoDownloadMode.wholeShow => tr(
                    'Tout ce que le serveur a de la série descend, sauf ce '
                    'que vous avez vu : à réserver aux séries qu’on emporte.'),
                AutoDownloadMode.off =>
                  tr('Rien ne descend sans que vous le demandiez.'),
              },
              children: [
                SettingsChoiceTile<AutoDownloadMode>(
                  title: tr('Téléchargement automatique'),
                  value: preferences.mode,
                  options: [
                    (AutoDownloadMode.keepAhead, tr('Garder de l’avance')),
                    (AutoDownloadMode.wholeShow, tr('Toute la série')),
                    (AutoDownloadMode.off, tr('Désactivé')),
                  ],
                  onChanged: preferences.setMode,
                ),
                if (preferences.mode == AutoDownloadMode.keepAhead)
                  SettingsChoiceTile<int>(
                    title: tr('Épisodes d’avance'),
                    value: preferences.keepAhead,
                    options: const [
                      (2, '2'),
                      (3, '3'),
                      (4, '4'),
                      (5, '5'),
                      (6, '6'),
                      (8, '8'),
                      (10, '10'),
                    ],
                    onChanged: preferences.setKeepAhead,
                  ),
              ],
            ),
            SettingsGroup(
              icon: Icons.wifi_rounded,
              title: tr('Réseau'),
              subtitle: tr('Les fichiers arrivent en qualité d’origine'),
              footer: tr('Ce qui attend un réseau libre repart tout seul dès '
                  'qu’il y en a un.'),
              children: [
                SettingsChoiceTile<MeteredPolicy>(
                  title: tr('Sur un réseau limité'),
                  subtitle: _networkLine(network),
                  value: preferences.meteredPolicy,
                  options: [
                    (MeteredPolicy.ask, tr('Demander')),
                    (MeteredPolicy.always, tr('Télécharger')),
                    (MeteredPolicy.never, tr('Wi-Fi uniquement')),
                  ],
                  onChanged: preferences.setMeteredPolicy,
                ),
              ],
            ),
            const ImageCacheGroup(),
          ]),
        ],
      ],
    );
  }

  /// Ce que l'app voit du réseau, écrit là où la décision se prend : sans ça,
  /// « Wi-Fi uniquement » est un réglage dont on ne sait pas s'il s'applique.
  static String _networkLine(NetworkStatus network) {
    if (network.isDisconnected) {
      return tr(
          'Aucun réseau pour l’instant. Ce qui est en file partira au retour '
          'de la connexion.');
    }
    if (network.isMetered) {
      return network.kind == NetworkKind.mobile
          ? tr('Vous êtes en données mobiles.')
          : tr('Le réseau actuel est signalé comme limité.');
    }
    return tr('Le réseau actuel n’est pas limité.');
  }

  Future<void> _deleteWatched(BuildContext context) async {
    final manager = context.read<DownloadManager>();
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await manager.deleteWatched();
    messenger.showSnackBar(SnackBar(
      content: Text(deleted == 0
          ? tr('Aucun média vu à retirer')
          : tr('{0} média{1}',
              [deleted, deleted > 1 ? tr('s supprimés') : tr(' supprimé')])),
    ));
  }
}

/// Ce que l'appareil garde hors ligne, en un chiffre qu'on lit de loin : la
/// place prise, puis combien de médias.
class _OfflineSummary extends StatelessWidget {
  const _OfflineSummary({
    required this.count,
    required this.bytes,
    required this.onDeleteWatched,
  });

  final int count;
  final int bytes;
  final VoidCallback onDeleteWatched;

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(24, 20, 20, 20),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatBytes(bytes),
                  style: const TextStyle(
                    fontSize: AppType.display,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  count == 0
                      ? tr('Rien de gardé hors ligne pour l’instant.')
                      : tr('{0} média{1} gardé{2} hors ligne sur cet appareil',
                          [count, count > 1 ? 's' : '', count > 1 ? 's' : '']),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
              ],
            ),
          ),
          if (count > 0)
            OutlinedButton(
              onPressed: onDeleteWatched,
              child: Text(tr('Retirer les vus')),
            ),
        ],
      ),
    );
  }
}
