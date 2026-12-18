import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../services/notices/notices.dart';
import '../../theme/app_icons.dart';
import '../../widgets/global/onyx_menu.dart';
import '../settings/widgets/admin_prompts.dart';
import 'title_age_dialog.dart';

/// Les lignes « Ajouter à Léa » et « Cacher à Léa » du menu « Plus » d'une
/// fiche : un parent ouvre à son enfant un titre que l'âge lui cache, ou lui en
/// cache un qui est de son âge (ADR
/// 2026-12-18-fytroz-parent-d-un-profil-enfant et
/// 2026-12-18-fytroz-la-page-de-l-enfant).
///
/// Les enfants viennent du compte en session, donc les lignes sont là dès
/// l'ouverture de la fiche ; ce que chacun voit arrive ensuite du serveur. Sans
/// enfant, rien n'est demandé et [builder] reçoit une liste vide.
class ChildTitleItems extends StatefulWidget {
  const ChildTitleItems({
    super.key,
    required this.media,
    required this.builder,
  });

  final Media media;
  final Widget Function(List<OnyxMenuItem<VoidCallback>> items) builder;

  @override
  State<ChildTitleItems> createState() => _ChildTitleItemsState();
}

class _ChildTitleItemsState extends State<ChildTitleItems> {
  TitleChildren? _title;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ChildTitleItems old) {
    super.didUpdateWidget(old);
    if (old.media.id == widget.media.id) return;
    _title = null;
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final mediaId = widget.media.id;
    if (mediaId <= 0 || (auth.currentUser?.children.isEmpty ?? true)) return;
    try {
      final title = await auth.apiClient.getTitleChildren(mediaId);
      if (mounted && widget.media.id == mediaId) setState(() => _title = title);
    } catch (e) {
      // Les lignes restent, sans dire ce que l'enfant voit déjà : ajouter deux
      // fois le même titre ne change rien.
      debugPrint('ChildTitleItems: $e');
    }
  }

  Future<void> _change(AccountRef child, ChildTitleMark? mark) async {
    if (_busy) return;
    final media = widget.media;
    setState(() => _busy = true);
    try {
      final title = await context
          .read<AuthProvider>()
          .apiClient
          .setTitleForChild(media.id, child.id, mark: mark);
      final visible = title.of(child.id)?.visible ?? false;
      final names = [media.title, child.username];
      Notices.confirm(switch ((mark, visible)) {
        (ChildTitleMark.added, _) => tr('{0} : ajouté à {1}', names),
        (ChildTitleMark.hidden, _) => tr('{0} : caché à {1}', names),
        // Le choix est effacé : c'est l'âge qui répond, dans les deux sens.
        (null, true) => tr('{0} : visible par {1}, à son âge', names),
        (null, false) => tr('{0} : plus visible par {1}', names),
      });
      if (mounted && widget.media.id == media.id) {
        setState(() => _title = title);
      }
    } catch (e) {
      Notices.confirm(adminErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Pourquoi la ligne est là, ou pourquoi elle est grisée.
  String? _reason(ChildAccess? access) {
    if (access == null) return null;
    if (access.added) return tr('Ajouté par un parent');
    if (access.hidden) return tr('Caché par un parent');
    if (access.visible) return tr('Déjà visible à son âge');
    if (access.selectionOnly) return tr('Caché · sélection seulement');
    final age = _title?.age;
    return age == null
        ? tr('Caché · âge inconnu')
        : tr('Caché · {0}', [titleAgeLabel(age)]);
  }

  @override
  Widget build(BuildContext context) {
    final children = widget.media.id <= 0
        ? const <AccountRef>[]
        : context.watch<AuthProvider>().currentUser?.children ?? const [];
    return widget.builder([
      for (final (index, child) in children.indexed)
        _item(child, _title?.of(child.id), first: index == 0),
    ]);
  }

  OnyxMenuItem<VoidCallback> _item(
    AccountRef child,
    ChildAccess? access, {
    required bool first,
  }) {
    final name = [child.username];
    // Une seule ligne par enfant : elle défait le choix du parent quand il y en
    // a un, sinon elle propose le contraire de ce que l'âge décide.
    final (mark, icon, label) = switch (access) {
      ChildAccess(added: true) => (
          null,
          AppIcons.close,
          tr('Retirer de {0}', name)
        ),
      ChildAccess(hidden: true) => (
          null,
          AppIcons.visible,
          tr('Ne plus cacher à {0}', name)
        ),
      ChildAccess(visible: true, canHide: true) => (
          ChildTitleMark.hidden,
          AppIcons.hidden,
          tr('Cacher à {0}', name)
        ),
      _ => (ChildTitleMark.added, AppIcons.add, tr('Ajouter à {0}', name)),
    };
    // Un serveur d'avant « Cacher à » n'a rien à changer pour un titre visible.
    final nothingToDo = mark == ChildTitleMark.added && access?.visible == true;
    return OnyxMenuItem(
      value: () => _change(child, mark),
      enabled: !_busy && !nothingToDo,
      icon: icon,
      label: label,
      subtitle: _reason(access),
      section: first ? tr('Profils enfants') : null,
    );
  }
}
