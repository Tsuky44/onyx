import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../providers/library_provider.dart';
import '../../../lists/add/title_pick_panel.dart';
import '../../../search/search_shelves.dart';
import '../admin_prompts.dart';
import '../media_thumb.dart';
import '../settings_ui.dart';

/// Envoie ce qu'un titre devient pour l'enfant ; null rend la main à l'âge.
typedef MarkChildTitle = Future<void> Function(
    Media media, ChildTitleMark? mark);

/// Ouvre la recherche de titres à ajouter à [child]. [titles] est ce que ses
/// parents ont déjà choisi pour lui.
Future<void> showChildTitlePicker(
  BuildContext context, {
  required AccountRef child,
  required List<ChildTitle> titles,
  required MarkChildTitle onMark,
  BuildContext? anchor,
}) =>
    showTitlePickPanel(
      context,
      anchor: anchor,
      builder: (_) =>
          ChildTitlePicker(child: child, titles: titles, onMark: onMark),
    );

/// Les films et les séries du serveur, avec une case : cochée, le titre est
/// ajouté à l'enfant. Chaque case part tout de suite au serveur, comme le
/// « + » d'une liste.
class ChildTitlePicker extends StatefulWidget {
  const ChildTitlePicker({
    super.key,
    required this.child,
    required this.titles,
    required this.onMark,
  });

  final AccountRef child;
  final List<ChildTitle> titles;
  final MarkChildTitle onMark;

  @override
  State<ChildTitlePicker> createState() => _ChildTitlePickerState();
}

class _ChildTitlePickerState extends State<ChildTitlePicker> {
  /// Les derniers titres du serveur, montrés tant que rien n'est tapé.
  static const _recent = 12;

  final _query = TextEditingController();
  TitlePickKind _kind = TitlePickKind.all;

  /// Les choix des parents à l'ouverture.
  late final Set<int> _addedBefore = {
    for (final title in widget.titles)
      if (!title.hidden) title.media.id,
  };
  late final Set<int> _hiddenBefore = {
    for (final title in widget.titles)
      if (title.hidden) title.media.id,
  };

  late final Set<int> _added = {..._addedBefore};

  /// Les cases dont l'envoi est en cours : un second appui attendrait une
  /// réponse que le premier n'a pas encore.
  final Set<int> _sending = {};

  @override
  void initState() {
    super.initState();
    // Le chargement prévient ses écouteurs tout de suite : pas pendant la
    // construction de ce panneau.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LibraryProvider>().ensureCatalogLoaded();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _show(int id, {required bool added}) =>
      setState(() => added ? _added.add(id) : _added.remove(id));

  /// La case bouge sans attendre le serveur, et revient s'il refuse.
  Future<void> _toggle(Media media) async {
    final id = media.id;
    if (!_sending.add(id)) return;
    final adding = !_added.contains(id);
    _show(id, added: adding);
    try {
      await widget.onMark(
        media,
        adding
            ? ChildTitleMark.added
            // Décocher un titre qui était caché le recache : le geste annulé
            // ne doit pas l'ouvrir à l'enfant.
            : _hiddenBefore.contains(id)
                ? ChildTitleMark.hidden
                : null,
      );
    } catch (e) {
      if (mounted) {
        _show(id, added: !adding);
        showSettingsSnack(context, adminErrorText(e), error: true);
      }
    } finally {
      _sending.remove(id);
    }
  }

  String _details(Media media) {
    if (!_added.contains(media.id) && _hiddenBefore.contains(media.id)) {
      return tr('Caché par un parent');
    }
    final date = media.releaseDate ?? '';
    return [
      if (date.length >= 4) date.substring(0, 4),
      media.type == MediaType.show ? tr('Série') : tr('Film'),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final query = _query.text.trim();
    final found = [
      for (final media in query.isEmpty
          ? SearchShelves.recentlyAdded(library, _recent)
          : library.searchCatalog(query))
        if (_kind.keeps(isShow: media.type == MediaType.show)) media,
    ];
    final added = _added.difference(_addedBefore).length;
    return TitlePickPanel(
      title: tr('Ajouter à {0}', [widget.child.username]),
      query: _query,
      onQueryChanged: () => setState(() {}),
      kind: _kind,
      onKindChanged: (kind) => setState(() => _kind = kind),
      rows: [
        if (found.isNotEmpty)
          TitlePickHeading(query.isEmpty
              ? tr('Derniers ajouts du serveur')
              : tr('Sur ton serveur')),
        for (final media in found)
          SettingsTile(
            key: ValueKey(media.id),
            leading: MediaThumb(
              posterUrl: media.posterUrl ?? '',
              width: 34,
              isShow: media.type == MediaType.show,
            ),
            title: media.title,
            subtitle: _details(media),
            compactTrailing: true,
            trailing: Checkbox(
              value: _added.contains(media.id),
              onChanged: (_) => _toggle(media),
            ),
            onTap: () => _toggle(media),
          ),
      ],
      status: added == 0
          ? tr('Cocher un titre l’ajoute tout de suite.')
          : trPlural(added, '{0} titre ajouté', '{0} titres ajoutés'),
    );
  }
}
