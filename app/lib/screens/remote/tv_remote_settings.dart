import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';

/// L'onglet « Paramètres » de la télécommande : tout ce que le menu à roue
/// crantée du lecteur de la télé propose. La qualité, le réglage qu'on vient
/// changer le plus souvent, est dépliée en tête ; les autres sont des lignes
/// qui ouvrent la liste de leurs choix.
///
/// Les choix et leurs libellés viennent de la télé (`settings` de son état) :
/// ce panneau ne propose rien qu'elle ne saurait appliquer.
class TvRemoteSettings extends StatelessWidget {
  const TvRemoteSettings({
    super.key,
    required this.state,
    required this.onAudio,
    required this.onSubtitle,
    required this.onSetting,
  });

  final RemotePlayerState state;
  final ValueChanged<String> onAudio;

  /// Vide : désactivés.
  final ValueChanged<String> onSubtitle;
  final void Function(RemoteSettingKey key, String choice) onSetting;

  /// Le titre d'un réglage, dans la langue de ce téléphone.
  static String title(RemoteSettingKey key) => switch (key) {
        RemoteSettingKey.quality => tr('Qualité'),
        RemoteSettingKey.speed => tr('Vitesse de lecture'),
        RemoteSettingKey.display => tr('Format d’image'),
        RemoteSettingKey.sleep => tr('Minuterie de veille'),
      };

  @override
  Widget build(BuildContext context) {
    final quality = state.setting(RemoteSettingKey.quality);
    final audio = state.audio;
    final subtitles = state.subtitles;
    final subtitlesOff = tr('Désactivés');
    final rows = <Widget>[
      if (audio.isNotEmpty)
        _Row(
          title: tr('Audio'),
          value: _chosen(audio) ?? '—',
          onTap: () => _choose(context, tr('Audio'), audio, onAudio),
        ),
      _Row(
        title: tr('Sous-titres'),
        value: _chosen(subtitles) ?? subtitlesOff,
        onTap: () => _choose(
          context,
          tr('Sous-titres'),
          [
            RemoteTrack(
                id: '',
                label: subtitlesOff,
                selected: !subtitles.any((t) => t.selected)),
            ...subtitles,
          ],
          onSubtitle,
        ),
      ),
      for (final key in const [
        RemoteSettingKey.speed,
        RemoteSettingKey.display,
        RemoteSettingKey.sleep,
      ])
        if (state.setting(key) case final setting?
            when setting.choices.isNotEmpty)
          _Row(
            title: title(key),
            value: _chosen(setting.choices) ?? '—',
            onTap: () => _choose(context, title(key), setting.choices,
                (choice) => onSetting(key, choice)),
          ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (quality != null && quality.choices.isNotEmpty) ...[
          _SectionHeader(title(RemoteSettingKey.quality)),
          _Group(children: [
            for (final choice in quality.choices)
              TvRemoteChoiceTile(
                choice: choice,
                onTap: () => onSetting(RemoteSettingKey.quality, choice.id),
              ),
          ]),
          const SizedBox(height: 18),
        ],
        _SectionHeader(tr('Lecture')),
        _Group(children: rows),
      ],
    );
  }

  static String? _chosen(List<RemoteTrack> choices) {
    final chosen = choices.where((c) => c.selected).firstOrNull;
    if (chosen == null) return null;
    return chosen.label.isEmpty ? tr('Piste sans nom') : chosen.label;
  }

  static Future<void> _choose(BuildContext context, String title,
          List<RemoteTrack> choices, ValueChanged<String> pick) =>
      showTvRemoteChoices(context,
          title: title, choices: choices, onChoose: pick);
}

/// La feuille des choix d'un réglage ou d'une liste de pistes, cochés comme la
/// télé les a choisis. Un choix part tout de suite et ferme la feuille.
Future<void> showTvRemoteChoices(
  BuildContext context, {
  required String title,
  required List<RemoteTrack> choices,
  required ValueChanged<String> onChoose,
}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surfaceElevated,
      builder: (sheet) => ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: AppType.headline, fontWeight: FontWeight.w700)),
            ),
            _Group(children: [
              for (final choice in choices)
                TvRemoteChoiceTile(
                  choice: choice,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    onChoose(choice.id);
                  },
                ),
            ]),
          ],
        ),
      ),
    );

/// Un choix : son libellé, la ligne qui le précise, une coche s'il est pris.
class TvRemoteChoiceTile extends StatelessWidget {
  const TvRemoteChoiceTile({
    super.key,
    required this.choice,
    required this.onTap,
  });

  final RemoteTrack choice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = choice.label.isEmpty ? tr('Piste sans nom') : choice.label;
    return Semantics(
      selected: choice.selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label,
                          style: TextStyle(
                              fontSize: AppType.callout,
                              fontWeight: choice.selected
                                  ? FontWeight.w600
                                  : FontWeight.w400)),
                      if (choice.detail.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(choice.detail,
                            style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: AppType.footnote)),
                      ],
                    ],
                  ),
                ),
                if (choice.selected)
                  const Icon(AppIcons.check, color: AppColors.accent, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.value, required this.onTap});

  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
            child: Row(
              children: [
                Text(title, style: const TextStyle(fontSize: AppType.callout)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(value,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.body)),
                ),
                const SizedBox(width: 4),
                const Icon(AppIcons.chevronRight,
                    size: 18, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                fontSize: AppType.footnote)),
      );
}

/// Les lignes d'une même carte, séparées par un filet.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        // Un Material, pas un simple fond : l'encre des lignes s'y dessine.
        child: Material(
          color: AppColors.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, indent: 16, color: AppColors.border),
                children[i],
              ],
            ],
          ),
        ),
      );
}
