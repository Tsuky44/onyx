import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_deferred_keyboard.dart';

/// Ce qu'on peut faire d'une catégorie quand la liste se range : la monter, la
/// descendre, la renommer, la supprimer. Une action nulle ne se propose pas
/// (monter la première, renommer « Sans catégorie »).
@immutable
class ListSectionControls {
  const ListSectionControls({
    this.onMoveUp,
    this.onMoveDown,
    this.onRename,
    this.onDelete,
  });

  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;
}

/// L'en-tête d'une catégorie d'une liste : son nom, ce qu'elle contient et ce
/// que le compte en a vu. Un appui la replie ou la déplie ([onToggle]), sauf
/// sur un téléviseur, où un arrêt de plus par catégorie ralentirait la
/// télécommande.
///
/// Avec [controls], la liste se range : les commandes de la catégorie se
/// posent à droite, le chevron seul la replie, et un appui sur son nom l'ouvre
/// à la saisie, sur place ([editing]). Une fenêtre pour un mot, c'était un
/// détour à chaque catégorie.
class ListSectionHeader extends StatelessWidget {
  const ListSectionHeader({
    super.key,
    required this.title,
    required this.total,
    required this.watched,
    this.collapsed = false,
    this.onToggle,
    this.controls,
    this.editing = false,
    this.onNameSubmitted,
  });

  final String title;
  final int total;
  final int watched;
  final bool collapsed;
  final VoidCallback? onToggle;
  final ListSectionControls? controls;

  /// Le nom se saisit dans l'en-tête.
  final bool editing;

  /// Le nom saisi, ou null quand on renonce (Échap).
  final ValueChanged<String?>? onNameSubmitted;

  static const TextStyle _nameStyle = TextStyle(
    color: AppColors.textPrimary,
    fontSize: AppType.title3,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
  );

  @override
  Widget build(BuildContext context) {
    final counts = Text(
      [
        trPlural(total, '{0} titre', '{0} titres'),
        if (watched > 0) trPlural(watched, '{0} vu', '{0} vus'),
      ].join(' · '),
      style: const TextStyle(
          color: AppColors.textSecondary, fontSize: AppType.subhead),
    );
    final name = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _nameStyle,
    );
    final toggle = onToggle;
    final controls = this.controls;
    final toggleLabel =
        collapsed ? tr('Déplier {0}', [title]) : tr('Replier {0}', [title]);
    final chevron = Icon(collapsed ? AppIcons.chevronRight : AppIcons.expand,
        size: 16, color: AppColors.textSecondary);

    final Widget lead;
    if (controls == null) {
      // À la lecture, tout l'en-tête replie la catégorie.
      final row = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (toggle != null) ...[chevron, const SizedBox(width: 8)],
          Flexible(child: name),
          const SizedBox(width: 12),
          counts,
        ],
      );
      lead = toggle == null
          ? Semantics(header: true, child: row)
          : Semantics(
              header: true,
              button: true,
              label: toggleLabel,
              excludeSemantics: true,
              child: InkWell(
                onTap: toggle,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: row,
                  ),
                ),
              ),
            );
    } else {
      final rename = controls.onRename;
      lead = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (toggle != null)
            IconButton(
              tooltip: toggleLabel,
              visualDensity: VisualDensity.compact,
              onPressed: toggle,
              icon: chevron,
            ),
          if (editing)
            Flexible(
              child: _NameField(
                initial: title,
                onSubmitted: onNameSubmitted ?? (_) {},
              ),
            )
          else
            Flexible(
              child: rename == null
                  ? Semantics(
                      header: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: name,
                      ),
                    )
                  : Semantics(
                      header: true,
                      button: true,
                      label: tr('Renommer {0}', [title]),
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: rename,
                        mouseCursor: SystemMouseCursors.text,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 8),
                          child: name,
                        ),
                      ),
                    ),
            ),
          const SizedBox(width: 8),
          counts,
        ],
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: lead,
            ),
          ),
          if (controls != null) ...[
            if (controls.onMoveUp != null || controls.onMoveDown != null) ...[
              IconButton(
                tooltip: tr('Monter {0}', [title]),
                onPressed: controls.onMoveUp,
                icon: const Icon(AppIcons.moveUp, size: 18),
              ),
              IconButton(
                tooltip: tr('Descendre {0}', [title]),
                onPressed: controls.onMoveDown,
                icon: const Icon(AppIcons.moveDown, size: 18),
              ),
            ],
            if (controls.onRename != null)
              IconButton(
                tooltip: tr('Renommer {0}', [title]),
                onPressed: controls.onRename,
                icon: const Icon(AppIcons.edit, size: 18),
              ),
            if (controls.onDelete != null)
              IconButton(
                tooltip: tr('Supprimer {0}', [title]),
                onPressed: controls.onDelete,
                icon: const Icon(AppIcons.delete, size: 18),
              ),
          ],
        ],
      ),
    );
  }
}

/// Le nom d'une catégorie, ouvert à la saisie dans son en-tête. Entrée ou un
/// appui ailleurs le valide, Échap y renonce. Le texte arrive sélectionné :
/// taper remplace le nom proposé d'une catégorie qu'on vient de créer.
class _NameField extends StatefulWidget {
  const _NameField({required this.initial, required this.onSubmitted});

  final String initial;
  final ValueChanged<String?> onSubmitted;

  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  /// La borne du serveur (`MaxSectionNameRunes`) : au-delà, il refuserait.
  static const int _maxLength = 60;

  late final TextEditingController _name =
      TextEditingController(text: widget.initial)
        ..selection =
            TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  final FocusNode _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_focus.hasFocus) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocus)
      ..dispose();
    _name.dispose();
    super.dispose();
  }

  // Quitter le champ, c'est garder ce qu'on y a écrit : rien ne se perd pour
  // avoir touché une affiche.
  void _onFocus() {
    if (!_focus.hasFocus) _finish(_name.text);
  }

  void _finish(String? name) {
    if (_done) return;
    _done = true;
    widget.onSubmitted(name?.trim());
  }

  @override
  Widget build(BuildContext context) {
    // Échap arrive ici en `DismissIntent`, par les raccourcis de l'application
    // (ceux de `WidgetsApp` au bureau, `TvBackKeyAction` sur téléviseur) : le
    // champ n'écoute aucune touche lui-même.
    return Actions(
      actions: <Type, Action<Intent>>{
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            _finish(null);
            return null;
          },
        ),
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: TvDeferredKeyboard(
          fieldFocusNode: _focus,
          builder: (context, focusNode, canRequestFocus) => TextField(
            controller: _name,
            focusNode: focusNode,
            canRequestFocus: canRequestFocus,
            autofocus: true,
            maxLength: _maxLength,
            style: ListSectionHeader._nameStyle,
            textInputAction: TextInputAction.done,
            onSubmitted: _finish,
            onTapOutside: (_) => _focus.unfocus(),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: tr('Nom de la catégorie'),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            ),
          ),
        ),
      ),
    );
  }
}
