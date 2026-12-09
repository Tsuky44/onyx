import 'package:material_ui/material_ui.dart';

import '../../../services/playback_preferences_storage.dart';
import '../../../utils/app_platform.dart';
import '../../player/display_frame_rate.dart';
import '../../player/playback/auto_quality.dart';
import '../../player/hardware_decoding.dart';
import '../../player/windows_video_render.dart';
import '../widgets/settings_dropdown_label.dart';
import '../widgets/settings_ui.dart';
import 'playback_evening_preview.dart';
import 'playback_still_watching_group.dart';
import '../../../tv/tv_mode.dart';
import '../../../l10n/tr.dart';
import '../../../widgets/global/onyx_menu.dart';

class PlaybackPage extends StatefulWidget {
  const PlaybackPage({super.key});

  @override
  State<PlaybackPage> createState() => _PlaybackPageState();
}

class _PlaybackPageState extends State<PlaybackPage> {
  final _storage = PlaybackPreferencesStorage();
  String? _audioLang;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _reload();
    // Un réglage changé depuis un autre appareil peut arriver pendant que la
    // page est ouverte : elle l'affiche, et demande au compte où il en est.
    PlaybackPreferencesStorage.accountRevision.addListener(_reload);
    PlaybackPreferencesStorage.syncWithAccount();
  }

  @override
  void dispose() {
    PlaybackPreferencesStorage.accountRevision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    _storage.loadDefaultAudioLang().then((lang) {
      if (mounted) {
        setState(() {
          _audioLang = lang;
          _loaded = true;
        });
      }
    });
  }

  Future<void> _setAudioLang(String? lang) async {
    await _storage.saveDefaultAudioLang(lang);
    if (mounted) setState(() => _audioLang = lang);
  }

  @override
  Widget build(BuildContext context) {
    final options = PlaybackPreferencesStorage.audioLanguageOptions;
    final current = options
            .where((o) => o.code == _audioLang)
            .map((o) => tr(o.label))
            .firstOrNull ??
        tr(options.first.label);

    return SettingsPage(
      title: tr('Lecture'),
      description: tr('Comment les films et les séries se lisent.'),
      // Seule, hors de l'écran des paramètres, la page garde sa colonne.
      maxWidth: SettingsPage.cardsMaxWidth,
      fill: true,
      inlineDescription: true,
      children: [
        // Deux portées, chacune sous son intertitre (ADR-0100) : ce qui suit
        // le compte à gauche, ce qui corrige cet appareil à droite. L'aperçu
        // de la soirée prend toute la largeur dessous (ADR
        // 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur).
        SettingsCardColumns(
          minColumnWidth: SettingsPage.userColumnMinWidth,
          flex: const [2, 1],
          columns: [
            [
              const SettingsScopeHeading(SettingsScope.account),
              SettingsCardRow(children: [
                SettingsGroup(
                  icon: Icons.graphic_eq_rounded,
                  title: tr('Audio et séries'),
                  children: [
                    SettingsTile(
                      title: tr('Langue audio par défaut'),
                      subtitle: tr('Quand une piste dans cette langue existe.'),
                      showChevron: false,
                      trailing: !_loaded
                          ? null
                          : OnyxMenuButton<String?>(
                              tooltip: tr('Langue audio par défaut'),
                              onSelected: _setAudioLang,
                              items: [
                                for (final option in options)
                                  OnyxMenuItem<String?>(
                                    value: option.code,
                                    label: tr(option.label),
                                    checked: option.code == _audioLang,
                                  ),
                              ],
                              child: SettingsDropdownLabel(current),
                            ),
                    ),
                    SettingsSwitchTile(
                      title: tr('Passer le récap automatiquement'),
                      subtitle: tr('Au bout de 5 secondes ; un geste annule le '
                          'saut.'),
                      value: PlaybackPreferencesStorage.autoSkipRecap,
                      onChanged: (value) async {
                        await PlaybackPreferencesStorage.setAutoSkipRecap(
                            value);
                        if (mounted) setState(() {});
                      },
                    ),
                    SettingsSwitchTile(
                      title: tr('Passer l’intro automatiquement'),
                      subtitle: tr('Au bout de 5 secondes ; un geste annule le '
                          'saut.'),
                      value: PlaybackPreferencesStorage.autoSkipIntro,
                      onChanged: (value) async {
                        await PlaybackPreferencesStorage.setAutoSkipIntro(
                            value);
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
                StillWatchingSettingsGroup(
                  value: PlaybackPreferencesStorage.stillWatching,
                  onChanged: (value) async {
                    await PlaybackPreferencesStorage.setStillWatching(value);
                    if (mounted) setState(() {});
                  },
                ),
              ]),
            ],
            [
              const SettingsScopeHeading(SettingsScope.device),
              SettingsGroup(
                icon: Icons.tv_rounded,
                // AetherEngine, sur les appareils Apple, choisit seul entre
                // décodeur matériel et FFmpeg : il ne reste que le réseau.
                title:
                    AppPlatform.isApple ? tr('Réseau') : tr('Vidéo et réseau'),
                // Ils corrigent le matériel et la ligne de cet appareil : les
                // envoyer sur un autre y casserait une lecture qui marchait
                // (ADR-0004, ADR-0056).
                children: [
                  if (!AppPlatform.isApple)
                    SettingsChoiceTile<HardwareDecodingPreference>(
                      title: tr('Décodage matériel'),
                      // Sous Windows, le rendu Direct3D 11 décode toujours sans
                      // copie (ADR-0158) : « Compatible » ne vaut que pour
                      // l'ancien.
                      subtitle: AppPlatform.isWindows
                          ? tr(
                              '« Compatible » si l’image est noire ou verte avec '
                              'le rendu Ancien.')
                          : tr('« Compatible » si l’image est noire ou verte '
                              'alors que le son fonctionne.'),
                      footnote: tr('Prend effet à la prochaine lecture.'),
                      value: HardwareDecoding.preference,
                      options: [
                        (HardwareDecodingPreference.auto, tr('Rapide')),
                        (HardwareDecodingPreference.copy, tr('Compatible')),
                        (HardwareDecodingPreference.off, tr('Logiciel')),
                      ],
                      onChanged: (value) async {
                        await HardwareDecoding.setPreference(value);
                        if (mounted) setState(() {});
                      },
                    ),
                  // Les deux rendus de Windows cohabitent (ADR-0158, phase 2) :
                  // le choix est ouvert à tous, Automatique par défaut.
                  if (AppPlatform.isWindows)
                    SettingsChoiceTile<WindowsVideoRenderChoice>(
                      title: tr('Rendu vidéo'),
                      subtitle: tr('Automatique : le nouveau, et l’ancien dès '
                          'qu’il ne montre rien.'),
                      value: WindowsVideoRender.stored,
                      options: [
                        (WindowsVideoRenderChoice.auto, tr('Automatique')),
                        (WindowsVideoRenderChoice.d3d11, tr('Nouveau')),
                        (WindowsVideoRenderChoice.legacy, tr('Ancien')),
                      ],
                      onChanged: (value) async {
                        await WindowsVideoRender.setChoice(value);
                        if (mounted) setState(() {});
                      },
                    ),
                  // Android seul laisse une app choisir le mode d'affichage.
                  if (AppPlatform.isAndroid)
                    SettingsSwitchTile(
                      title: tr('Adapter l’écran au film'),
                      subtitle: tr(
                          'Cale la fréquence du téléviseur sur celle du '
                          'film. À couper si la lecture se fige au démarrage.'),
                      value: DisplayFrameRate.enabled,
                      onChanged: (value) async {
                        await DisplayFrameRate.setEnabled(value);
                        if (mounted) setState(() {});
                      },
                    ),
                  SettingsSwitchTile(
                    title: tr('Qualité automatique'),
                    subtitle:
                        tr('Baisse le débit avant que l’image ne se fige, '
                            'puis le remonte.'),
                    value: AutoQualityPreference.enabled,
                    onChanged: (value) async {
                      await AutoQualityPreference.setEnabled(value);
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
        // Une illustration, rien à y régler : sur un téléviseur elle ne
        // serait qu'une étape de plus pour la télécommande.
        if (!TvScope.of(context))
          PlaybackEveningPreview(
            skipRecap: PlaybackPreferencesStorage.autoSkipRecap,
            skipIntro: PlaybackPreferencesStorage.autoSkipIntro,
            stillWatching: PlaybackPreferencesStorage.stillWatching,
          ),
      ],
    );
  }
}
