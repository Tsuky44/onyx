import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/watch_list.dart';
import '../../providers/watch_lists_provider.dart';
import '../../widgets/global/onyx_toast.dart';
import 'list_detail_view.dart';
import 'widgets/list_section_dialogs.dart';

/// Ce que le serveur dit d'un refus (`{"error": "…"}`), ou [fallback] quand il
/// ne dit rien de lisible.
String listErrorText(Object error, String fallback) {
  final data = error is DioException ? error.response?.data : null;
  return data is Map && data['error'] != null
      ? data['error'].toString()
      : fallback;
}

/// Ranger une liste : créer, renommer, supprimer, monter et descendre ses
/// catégories, y ranger des titres. L'écran appelle, cette classe demande ce
/// qu'il faut (un nom, une confirmation, une catégorie), écrit par le
/// provider et dit ce qui a échoué.
///
/// Le provider peint le résultat tout de suite et relit la liste ensuite :
/// un refus du serveur se voit au retour à l'état d'avant, et à la phrase.
class ListSectionActions {
  ListSectionActions(this._state, this._provider, this.listId);

  final State _state;
  final WatchListsProvider _provider;
  final int listId;

  void _fail(Object error, String what, String fallback) {
    debugPrint('ListSectionActions: $what failed: $error');
    if (_state.mounted) {
      showOnyxToast(_state.context, listErrorText(error, fallback), error: true);
    }
  }

  /// Demande un nom et crée la catégorie, à la fin de la liste. Null quand on
  /// annule ou que le serveur refuse.
  Future<WatchListSection?> create() async {
    final name = await showSectionNameDialog(_state.context);
    if (name == null || !_state.mounted) return null;
    try {
      return await _provider.createSection(listId, name);
    } catch (e) {
      _fail(e, 'create section',
          tr('La catégorie n’a pas pu être créée. Réessayez.'));
      return null;
    }
  }

  Future<void> rename(WatchListSection section) async {
    final name = await showSectionNameDialog(_state.context, existing: section);
    if (name == null || name == section.name || !_state.mounted) return;
    try {
      await _provider.renameSection(listId, section.id, name);
    } catch (e) {
      _fail(e, 'rename section', tr('La catégorie n’a pas pu être renommée.'));
    }
  }

  /// Supprime une catégorie. Une catégorie vide part sans question ; une
  /// autre demande d'abord, en disant que ses titres restent.
  Future<void> delete(WatchListGroup group) async {
    final section = group.section;
    if (section == null) return;
    if (group.total > 0 &&
        !await confirmDeleteSection(_state.context, section, group.total)) {
      return;
    }
    if (!_state.mounted) return;
    try {
      await _provider.deleteSection(listId, section.id);
    } catch (e) {
      _fail(e, 'delete section', tr('La catégorie n’a pas pu être supprimée.'));
    }
  }

  /// Monte ([delta] -1) ou descend (+1) une catégorie d'un cran.
  Future<void> move(
      List<WatchListSection> sections, WatchListSection section, int delta) async {
    final ids = [for (final s in sections) s.id];
    final from = ids.indexOf(section.id);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= ids.length) return;
    ids
      ..removeAt(from)
      ..insert(to, section.id);
    try {
      await _provider.orderSections(listId, ids);
    } catch (e) {
      _fail(e, 'order sections',
          tr('L’ordre des catégories n’a pas pu être enregistré.'));
    }
  }

  /// « Ranger dans… » : demande la catégorie dans un menu collé à [anchor],
  /// la crée s'il le faut, puis y range [items] à la suite de ce qu'elle a.
  /// Rend vrai quand les titres ont été rangés.
  Future<bool> file(
    List<WatchListItem> items, {
    required BuildContext anchor,
    required List<WatchListSection> sections,
  }) async {
    if (items.isEmpty) return false;
    final target = await showSectionPicker(
      _state.context,
      anchor: anchor,
      sections: sections,
      current: items.length == 1 ? items.single.sectionId : null,
    );
    if (target == null || !_state.mounted) return false;
    var sectionId = target.sectionId;
    var name = sectionId == 0
        ? null
        : sections.where((s) => s.id == sectionId).firstOrNull?.name;
    if (target.isNew) {
      final created = await create();
      if (created == null || !_state.mounted) return false;
      sectionId = created.id;
      name = created.name;
    }
    // Dans l'ordre de la liste, pas celui où on les a cochés : ranger une
    // saga entière la garde dans son ordre.
    final ordered = arrangeListItems(items, order: WatchListOrder.manual);
    try {
      await _provider
          .arrangeItems(listId, sectionId, [for (final i in ordered) i.id]);
    } catch (e) {
      _fail(e, 'file items', tr('Les titres n’ont pas pu être rangés.'));
      return false;
    }
    if (!_state.mounted) return true;
    showOnyxToast(
      _state.context,
      name == null
          ? trPlural(items.length, '{0} titre sorti de sa catégorie',
              '{0} titres sortis de leur catégorie')
          : trPlural(items.length, '{0} titre rangé dans « {1} »',
              '{0} titres rangés dans « {1} »', [name]),
    );
    return true;
  }

  /// Un titre glissé est lâché dans la catégorie [sectionId], sur le titre
  /// [targetId] dont il prend la place, ou à la fin sans lui.
  Future<void> drop(List<WatchListItem> all, int itemId, int sectionId,
      {int? targetId}) async {
    final order = dropOrder(all,
        movedId: itemId, sectionId: sectionId, targetId: targetId);
    try {
      await _provider.arrangeItems(listId, sectionId, order);
    } catch (e) {
      _fail(e, 'drop item', tr('Le titre n’a pas pu être rangé.'));
    }
  }
}
