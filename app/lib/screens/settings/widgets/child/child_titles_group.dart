import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../theme/app_icons.dart';
import '../../../library/movie_detail_screen.dart';
import '../../../library/show_detail_screen.dart';
import '../../../library/title_age_dialog.dart' show titleAgeLabel;
import '../media_thumb.dart';
import '../settings_ui.dart';

/// Les titres choisis pour l'enfant, ajoutés ou cachés, et de quoi revenir
/// dessus sans les chercher dans la bibliothèque.
class ChildTitlesGroup extends StatefulWidget {
  const ChildTitlesGroup({
    super.key,
    required this.titles,
    required this.hidden,
    required this.onClear,
    this.onAdd,
  });

  final List<ChildTitle> titles;

  /// Les titres cachés plutôt que les ajoutés.
  final bool hidden;

  /// Efface le choix : l'âge du titre décide de nouveau. Null pendant un envoi.
  final ValueChanged<ChildTitle>? onClear;

  /// Cherche des titres à ajouter, depuis le bouton reçu. Null pendant un
  /// envoi ; les titres cachés n'ont pas ce bouton.
  final ValueChanged<BuildContext>? onAdd;

  @override
  State<ChildTitlesGroup> createState() => _ChildTitlesGroupState();
}

class _ChildTitlesGroupState extends State<ChildTitlesGroup> {
  static const _shownFirst = 6;
  bool _all = false;

  void _open(Media media) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => media.type == MediaType.show
            ? ShowDetailScreen(show: media)
            : MovieDetailScreen(movie: media),
      ));

  String _details(ChildTitle title) => [
        switch ((title.hidden, title.by)) {
          (true, '') => tr('Caché par un parent'),
          (true, final by) => tr('Caché par {0}', [by]),
          (false, '') => tr('Ajouté par un parent'),
          (false, final by) => tr('Ajouté par {0}', [by]),
        },
        relativeTime(title.at),
        if (title.age case final age?) titleAgeLabel(age),
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final titles = [
      for (final title in widget.titles)
        if (title.hidden == widget.hidden) title,
    ];
    final clear = widget.onClear;
    final add = widget.onAdd;
    return SettingsGroup(
      icon: widget.hidden ? AppIcons.blocked : AppIcons.add,
      title: widget.hidden ? tr('Titres cachés') : tr('Titres ajoutés'),
      trailing: widget.hidden
          ? null
          : Builder(
              builder: (button) => TextButton.icon(
                onPressed: add == null ? null : () => add(button),
                icon: const Icon(AppIcons.search, size: 16),
                label: Text(tr('Ajouter')),
              ),
            ),
      footer: widget.hidden
          ? tr('Depuis « Plus », sur la fiche d’un film ou d’une série.')
          : tr('Ou depuis « Plus », sur la fiche d’un film ou d’une série.'),
      children: [
        if (titles.isEmpty)
          SettingsEmptyNote(widget.hidden
              ? tr('Aucun titre caché.')
              : tr('Aucun titre ajouté.'))
        else ...[
          for (final title in _all ? titles : titles.take(_shownFirst))
            SettingsTile(
              key: ValueKey(title.media.id),
              leading: MediaThumb(
                posterUrl: title.media.posterUrl ?? '',
                width: 36,
                isShow: title.media.type == MediaType.show,
              ),
              title: title.media.title,
              subtitle: _details(title),
              onTap: () => _open(title.media),
              compactTrailing: true,
              trailing: IconButton(
                icon: const Icon(AppIcons.close, size: 18),
                tooltip: widget.hidden ? tr('Ne plus cacher') : tr('Retirer'),
                onPressed: clear == null ? null : () => clear(title),
              ),
            ),
          if (titles.length > _shownFirst)
            SettingsTile(
              icon: _all ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              title: _all
                  ? tr('Afficher moins')
                  : tr('Afficher plus ({0})', [titles.length - _shownFirst]),
              showChevron: false,
              onTap: () => setState(() => _all = !_all),
            ),
        ],
      ],
    );
  }
}
