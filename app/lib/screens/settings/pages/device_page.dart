import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../services/new_episodes/new_episode_alerts.dart';
import '../../../tv/tv_mode.dart';
import '../../../tv/tv_navigation_sound.dart';
import '../../../utils/app_platform.dart';
import 'logs_page.dart';
import '../widgets/about_group.dart';
import '../widgets/device_summary_card.dart';
import '../widgets/download_settings_groups.dart';
import '../widgets/image_cache_group.dart';
import '../widgets/lite_mode_tile.dart';
import '../widgets/navigation_sound_tile.dart';
import '../widgets/new_episode_alerts_group.dart';
import '../../../navigation/shell_navigator.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/global/interface_tour/interface_tour.dart';
import '../../../widgets/global/resume_preview/hover_preview_preference.dart';
import '../widgets/settings_ui.dart';
import '../../../l10n/app_language.dart';
import '../../../l10n/tr.dart';

class DevicePage extends StatefulWidget {
  const DevicePage({super.key});

  @override
  State<DevicePage> createState() => _DevicePageState();
}

class _DevicePageState extends State<DevicePage> {
  @override
  Widget build(BuildContext context) {
    final isTv = TvScope.of(context);
    final detected =
        TvMode.detected ? tr('un téléviseur') : tr('un appareil tactile');
    // Un navigateur garde ses images et n'a pas de dossier privé où garder un
    // film. Une Apple TV n'en a qu'un que le système vide à sa guise : elle
    // ne garde que le cache des images.
    final downloads = !AppPlatform.isWeb && !AppPlatform.isTvOS;

    final display = SettingsGroup(
      icon: Icons.desktop_windows_outlined,
      title: tr('Affichage et langue'),
      subtitle: tr('Comment Onyx se dessine ici'),
      children: [
        // Sur une Apple TV le mode télécommande est le seul possible :
        // rien à régler (voir [TvMode]).
        if (!AppPlatform.isTvOS)
          SettingsChoiceTile<TvModePreference>(
            title: tr('Mode télécommande'),
            subtitle: tr('Cet appareil est détecté comme {0}.', [detected]),
            value: TvMode.preference,
            options: [
              (TvModePreference.auto, tr('Auto')),
              (TvModePreference.on, tr('Activé')),
              (TvModePreference.off, tr('Désactivé')),
            ],
            onChanged: (value) async {
              await TvMode.setPreference(value);
              if (mounted) setState(() {});
            },
          ),
        const LiteModeTile(),
        if (HoverPreviewPreference.supported && !isTv)
          SettingsSwitchTile(
            title: tr('Aperçu au survol'),
            subtitle: tr('Une carte de « Reprendre » survolée montre '
                'où vous en êtes.'),
            value: HoverPreviewPreference.enabled,
            onChanged: (value) async {
              await HoverPreviewPreference.setEnabled(value);
              if (mounted) setState(() {});
            },
          ),
        SettingsChoiceTile<AppLanguage?>(
          title: tr('Langue de l’interface'),
          subtitle: tr('« Auto » suit la langue de cet appareil.'),
          value: AppLanguage.chosen,
          options: [
            (null, tr('Auto')),
            for (final language in AppLanguage.values)
              (language, language.nativeName),
          ],
          onChanged: AppLanguage.choose,
        ),
      ],
    );

    final help = SettingsGroup(
      icon: Icons.help_outline_rounded,
      title: tr('Aide'),
      subtitle: tr('Quand quelque chose coince'),
      children: [
        // Hors ligne il n'y a que les téléchargements à l'écran : la
        // présentation n'aurait rien de ce qu'elle décrit à montrer.
        if (!context.watch<AuthProvider>().isOfflineSession)
          SettingsTile(
            title: tr('Revoir la présentation'),
            subtitle: tr('Rejoue le tour de l’accueil et de la '
                'navigation.'),
            onTap: () {
              // Les paramètres peuvent être ouverts sous la barre
              // d'Onyx : la présentation a besoin des onglets nus.
              final root = Navigator.of(context, rootNavigator: true);
              shellNavigatorKey.currentState
                  ?.popUntil((route) => route.isFirst);
              root.popUntil((route) => route.isFirst);
              InterfaceTourReplay.request();
            },
          ),
        SettingsTile(
          title: tr('Journal'),
          subtitle: tr('Journaux de l’app et des lectures, pour '
              'comprendre une erreur'),
          onTap: () => pushSettingsSubpage(
            context,
            title: tr('Journal'),
            builder: (_) => const LogsPage(),
          ),
        ),
      ],
    );

    // Trois colonnes, chacune sous son intertitre : on cherche l'affichage,
    // les téléchargements ou l'aide sans lire le reste. Elles se replient en
    // deux sur un écran moyen, et s'empilent dans l'ordre sur un téléphone et
    // un téléviseur (ADR-0121).
    return SettingsPage(
      title: tr('Cet appareil'),
      description: downloads
          ? tr('L’affichage, les téléchargements et l’aide de cet appareil. '
              'Rien ici ne suit votre compte.')
          : tr('L’affichage, la langue et les notifications de cet '
              'appareil. Rien ici ne suit votre compte.'),
      // Seule, hors de l'écran des paramètres, la page garde sa colonne.
      maxWidth: SettingsPage.cardsMaxWidth,
      fill: true,
      inlineDescription: true,
      children: [
        DeviceSummaryCard(storage: downloads),
        SettingsCardColumns(
          minColumnWidth: SettingsPage.userColumnMinWidth,
          columns: [
            [
              SettingsHeading(tr('Affichage')),
              display,
              if (NewEpisodeAlerts.supported) const NewEpisodeAlertsGroup(),
              // Sur Apple TV seulement : ailleurs le système joue ses
              // propres sons, ou n'en a pas.
              if (TvNavigationSound.supported)
                SettingsGroup(
                  icon: Icons.volume_up_outlined,
                  title: tr('Son'),
                  children: const [NavigationSoundTile()],
                ),
            ],
            if (!AppPlatform.isWeb)
              [
                SettingsHeading(downloads
                    ? tr('Téléchargements et stockage')
                    : tr('Stockage')),
                if (downloads) ...[
                  const AutoDownloadGroup(),
                  const DownloadNetworkGroup(),
                ],
                const ImageCacheGroup(),
              ],
            [
              SettingsHeading(tr('Aide')),
              help,
              const AboutGroup(showIdentity: false),
            ],
          ],
        ),
      ],
    );
  }
}
