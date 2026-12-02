import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../services/new_episodes/new_episode_alerts.dart';
import '../../../tv/tv_mode.dart';
import '../../../tv/tv_navigation_sound.dart';
import '../../../utils/app_platform.dart';
import 'logs_page.dart';
import '../widgets/about_group.dart';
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
    return SettingsPage(
      title: tr('Cet appareil'),
      description: tr('L’affichage, la langue et les notifications de cet '
          'appareil. Rien ici ne suit votre compte.'),
      maxWidth: SettingsPage.cardsMaxWidth,
      children: [
        SettingsCardRow(children: [
          SettingsGroup(
            icon: Icons.desktop_windows_outlined,
            title: tr('Affichage'),
            subtitle: tr('Comment Onyx se dessine ici'),
            children: [
              // Sur une Apple TV le mode télécommande est le seul possible :
              // rien à régler (voir [TvMode]).
              if (!AppPlatform.isTvOS)
                SettingsChoiceTile<TvModePreference>(
                  title: tr('Mode télécommande'),
                  subtitle:
                      tr('Cet appareil est détecté comme {0}.', [detected]),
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
            ],
          ),
          SettingsGroup(
            icon: Icons.translate_rounded,
            title: tr('Langue'),
            children: [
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
          ),
          if (NewEpisodeAlerts.supported) const NewEpisodeAlertsGroup(),
        ]),
        // Sur Apple TV seulement : ailleurs le système joue ses propres
        // sons, ou n'en a pas.
        if (TvNavigationSound.supported)
          SettingsGroup(
            icon: Icons.volume_up_outlined,
            title: tr('Son'),
            children: const [NavigationSoundTile()],
          ),
        SettingsCardRow(children: [
          SettingsGroup(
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
          ),
          const AboutGroup(),
        ]),
      ],
    );
  }
}
