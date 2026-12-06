import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/watch_list.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../../../widgets/global/onyx_menu.dart';

/// La borne du serveur (`MaxSectionNameRunes`) : au-delà, il refuserait.
const int _maxSectionName = 60;

/// Demande le nom d'une catégorie : une nouvelle, ou [existing] à renommer.
/// Null quand on annule.
Future<String?> showSectionNameDialog(BuildContext context,
    {WatchListSection? existing}) {
  return showOnyxDialog<String>(
    context: context,
    builder: (_) => _SectionNameDialog(existing: existing),
  );
}

class _SectionNameDialog extends StatefulWidget {
  const _SectionNameDialog({this.existing});

  final WatchListSection? existing;

  @override
  State<_SectionNameDialog> createState() => _SectionNameDialogState();
}

class _SectionNameDialogState extends State<_SectionNameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');

  bool get _canSave => _name.text.trim().isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_canSave) Navigator.of(context).pop(_name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final renaming = widget.existing != null;
    return OnyxDialog(
      icon: renaming ? AppIcons.edit : AppIcons.newSection,
      title: renaming ? tr('Renommer la catégorie') : tr('Nouvelle catégorie'),
      content: Padding(
        // L'étiquette du champ monte sur son bord : de l'air sous le titre.
        padding: const EdgeInsets.only(top: 10),
        child: TvDeferredKeyboard(
          builder: (context, focusNode, canRequestFocus) => TextField(
            controller: _name,
            focusNode: focusNode,
            canRequestFocus: canRequestFocus,
            autofocus: true,
            maxLength: _maxSectionName,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: tr('Nom'),
              hintText: tr('Phase 1'),
              counterText: '',
            ),
          ),
        ),
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
          label: renaming ? tr('Renommer') : tr('Créer'),
          primary: true,
          onPressed: _canSave ? _save : null,
        ),
      ],
    );
  }
}

/// Confirme la suppression d'une catégorie qui a des titres : ils restent dans
/// la liste, et la fenêtre le dit avant qu'on s'en inquiète.
Future<bool> confirmDeleteSection(
    BuildContext context, WatchListSection section, int itemCount) async {
  final confirmed = await showOnyxDialog<bool>(
    context: context,
    builder: (dialogContext) => OnyxDialog(
      icon: AppIcons.delete,
      destructive: true,
      title: tr('Supprimer « {0} » ?', [section.name]),
      message: trPlural(
          itemCount,
          'Son titre reste dans la liste, sans catégorie.',
          'Ses {0} titres restent dans la liste, sans catégorie.'),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        OnyxDialogAction(
          label: tr('Supprimer'),
          primary: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Où ranger des titres : une catégorie de la liste, hors catégorie
/// ([sectionId] 0), ou une catégorie à créer ([isNew]).
@immutable
class SectionTarget {
  const SectionTarget.section(this.sectionId) : isNew = false;
  const SectionTarget.create()
      : sectionId = 0,
        isNew = true;

  final int sectionId;
  final bool isNew;
}

/// « Ranger dans… » : les catégories de la liste dans leur ordre, « Sans
/// catégorie » puis « Nouvelle catégorie… », dans un menu collé à [anchor].
/// [current] coche la catégorie où le titre est déjà ; null quand on en range
/// plusieurs. Null quand on ferme sans choisir.
Future<SectionTarget?> showSectionPicker(
  BuildContext context, {
  required BuildContext anchor,
  required List<WatchListSection> sections,
  int? current,
}) async {
  // -1 : la catégorie à créer, qu'aucun identifiant du serveur ne porte.
  const create = -1;
  final pick = await showOnyxMenu<int>(
    context: context,
    anchorContext: anchor,
    items: [
      for (final (i, section) in sections.indexed)
        OnyxMenuItem(
          value: section.id,
          label: section.name,
          checked: section.id == current,
          section: i == 0 ? tr('Ranger dans') : null,
        ),
      if (sections.isNotEmpty)
        OnyxMenuItem(
          value: 0,
          label: tr('Sans catégorie'),
          checked: current == 0,
        ),
      OnyxMenuItem(
        value: create,
        label: tr('Nouvelle catégorie…'),
        icon: sections.isEmpty ? AppIcons.newSection : null,
      ),
    ],
  );
  if (pick == null) return null;
  return pick.value == create
      ? const SectionTarget.create()
      : SectionTarget.section(pick.value);
}
