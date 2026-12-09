import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../services/download_preferences.dart';
import '../../../services/network_status.dart';
import 'settings_ui.dart';

/// Ce que l'appareil rapatrie, et sur quel réseau il a le droit de le faire.
///
/// Des réglages d'appareil, comme le profil de lecture (ADR-0004) : c'est ce
/// téléphone-ci qui a un forfait et ce disque-là qui se remplit, pas le
/// compte. Ils vivaient dans leur propre page, « Téléchargements et
/// stockage » ; ils sont maintenant une colonne de « Cet appareil » (ADR
/// 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur).
class AutoDownloadGroup extends StatelessWidget {
  const AutoDownloadGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final preferences = context.watch<DownloadPreferences>();
    return SettingsGroup(
      icon: Icons.fast_forward_outlined,
      title: tr('Épisodes suivants'),
      subtitle: tr('Après un premier téléchargement'),
      footer: switch (preferences.mode) {
        AutoDownloadMode.keepAhead =>
          tr('Chaque épisode terminé libère une place, et la place se '
              'remplit avec le suivant.'),
        AutoDownloadMode.wholeShow =>
          tr('Tout ce que le serveur a de la série descend, sauf ce '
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
    );
  }
}

/// Le réseau sur lequel les téléchargements ont le droit de partir, avec ce
/// que l'app voit du réseau actuel.
class DownloadNetworkGroup extends StatelessWidget {
  const DownloadNetworkGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final preferences = context.watch<DownloadPreferences>();
    final network = context.watch<NetworkStatus>();
    return SettingsGroup(
      icon: Icons.wifi_rounded,
      title: tr('Réseau'),
      subtitle: tr('Les fichiers arrivent en qualité d’origine'),
      footer: tr('Ce qui attend un réseau libre repart tout seul dès '
          'qu’il y en a un.'),
      children: [
        SettingsChoiceTile<MeteredPolicy>(
          title: tr('Sur un réseau limité'),
          subtitle: networkLine(network),
          value: preferences.meteredPolicy,
          options: [
            (MeteredPolicy.ask, tr('Demander')),
            (MeteredPolicy.always, tr('Télécharger')),
            (MeteredPolicy.never, tr('Wi-Fi uniquement')),
          ],
          onChanged: preferences.setMeteredPolicy,
        ),
      ],
    );
  }

  /// Ce que l'app voit du réseau, écrit là où la décision se prend : sans ça,
  /// « Wi-Fi uniquement » est un réglage dont on ne sait pas s'il s'applique.
  static String networkLine(NetworkStatus network) {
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
}
