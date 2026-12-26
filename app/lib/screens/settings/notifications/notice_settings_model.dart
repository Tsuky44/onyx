import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../models/user.dart' show AccountRef;
import '../../../services/api_client.dart';
import '../../../services/notices/notices.dart';
import '../widgets/settings_ui.dart' show settingsErrorText;

/// Enregistre un réglage qu'on change plusieurs fois de suite : un envoi à la
/// fois, et toujours la dernière valeur de chaque chose réglée ([keyOf]). Deux
/// envois en même temps pouvaient arriver dans le désordre, et rendre à l'écran
/// l'avant-dernier choix.
class LatestSave<T> {
  LatestSave({
    required this.save,
    required this.keyOf,
    required this.onSaved,
    required this.onError,
  });

  final Future<void> Function(T value) save;
  final Object Function(T value) keyOf;

  /// Tout est parti : l'écran reprend ce que le serveur a rendu.
  final VoidCallback onSaved;
  final void Function(Object error) onError;

  final Map<Object, T> _waiting = {};
  bool _running = false;

  void push(T value) {
    _waiting[keyOf(value)] = value;
    if (!_running) unawaited(_run());
  }

  Future<void> _run() async {
    _running = true;
    try {
      while (_waiting.isNotEmpty) {
        await save(_waiting.remove(_waiting.keys.first) as T);
      }
      onSaved();
    } on Object catch (error) {
      _waiting.clear();
      onError(error);
    } finally {
      _running = false;
    }
  }
}

/// Les réglages du compte : ses appareils et le bon moment.
class AccountNoticeSettings extends ChangeNotifier {
  AccountNoticeSettings(this._api);

  final ApiClient _api;
  NotificationSettings? _settings;
  NotificationSettings? _answer;
  Object? _error;
  bool _supported = true;
  bool _disposed = false;

  /// Null tant que rien n'est lu.
  NotificationSettings? get settings => _settings;
  Object? get error => _error;

  /// Faux : le serveur est d'avant ces groupes.
  bool get supported => _supported;

  late final LatestSave<PersonalNotices> _saves = LatestSave(
    save: (personal) async {
      _answer = await _api.saveNotificationSettings(personal
          .copyWith(utcOffset: DateTime.now().timeZoneOffset.inMinutes));
    },
    keyOf: (_) => 'account',
    onSaved: () => _show(_answer!),
    onError: _failed,
  );

  Future<void> load() async {
    try {
      _supported = await _api.supportsNotificationKinds();
      if (_supported) {
        _show(await _api.getNotificationSettings());
        return;
      }
      _error = null;
    } on DioException catch (error) {
      _error = error;
    }
    _notify();
  }

  void _show(NotificationSettings settings) {
    _settings = settings;
    _error = null;
    _notify();
  }

  void _failed(Object error) {
    Notices.confirm(
        settingsErrorText(error, tr('Le réglage n’a pas été enregistré.')),
        error: true);
    unawaited(load());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void change(PersonalNotices personal) {
    final settings = _settings;
    if (settings == null) return;
    _settings = settings.copyWith(personal: personal);
    _notify();
    _saves.push(personal);
  }

  Future<void> setDevice(NoticeDevice device, bool enabled) async {
    final settings = _settings;
    if (settings == null) return;
    _settings = settings.copyWith(devices: [
      for (final other in settings.devices)
        other.id == device.id ? other.copyWith(enabled: enabled) : other,
    ]);
    _notify();
    try {
      _show(await _api.setNotificationDevice(device.id, enabled: enabled));
    } on DioException catch (error) {
      _failed(error);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Envoie l'exemple à cet appareil, et dit ce qu'il en est.
Future<void> sendNoticeSample(ApiClient api, String kind) async {
  try {
    await api.sendNotificationSample(kind);
    Notices.confirm(tr('Exemple envoyé à cet appareil.'));
  } on DioException catch (error) {
    Notices.confirm(
        settingsErrorText(error, tr('L’exemple n’est pas parti.')),
        error: true);
  }
}

/// Les groupes du serveur, et celui qu'on règle.
class GroupNoticeSettings extends ChangeNotifier {
  GroupNoticeSettings(this._api);

  final ApiClient _api;
  NoticeGroups? _data;
  NoticeGroups? _answer;
  int? _selected;
  Object? _error;
  bool _supported = true;
  bool _busy = false;
  bool _naming = false;
  bool _disposed = false;

  NoticeGroups? get data => _data;
  Object? get error => _error;
  bool get supported => _supported;

  /// Une création ou une suppression est en route.
  bool get busy => _busy;

  /// On écrit le nom du groupe affiché : un groupe tout neuf commence par là.
  bool get naming => _naming;

  NoticeGroup? get group {
    final groups = _data?.groups ?? const <NoticeGroup>[];
    return groups.where((group) => group.id == _selected).firstOrNull ??
        groups.firstOrNull;
  }

  late final LatestSave<NoticeGroup> _saves = LatestSave(
    save: (group) async => _answer = await _api.saveNoticeGroup(group),
    keyOf: (group) => group.id,
    onSaved: () => _show(_answer!),
    onError: _failed,
  );

  Future<void> load() async {
    try {
      _supported = await _api.supportsNotificationKinds();
      if (_supported) {
        _show(await _api.getNoticeGroups());
        return;
      }
      _error = null;
    } on DioException catch (error) {
      _error = error;
    }
    _notify();
  }

  void _show(NoticeGroups data) {
    _data = data;
    _error = null;
    _notify();
  }

  void _failed(Object error) {
    Notices.confirm(
        settingsErrorText(error, tr('Le réglage n’a pas été enregistré.')),
        error: true);
    unawaited(load());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void select(NoticeGroup group) {
    _selected = group.id;
    _naming = false;
    _notify();
  }

  void startNaming() {
    _naming = true;
    _notify();
  }

  /// Ferme le champ du nom. Vide ou inchangé, rien ne part : le groupe de
  /// départ se dit dans la langue de chacun tant que personne ne l'a renommé.
  void rename(NoticeGroup group, String text) {
    _naming = false;
    final name = text.trim();
    if (name.isEmpty || name == noticeGroupName(group.name)) {
      _notify();
      return;
    }
    change(group.copyWith(name: name));
  }

  List<NoticeKind> get kinds => _data?.kinds ?? const [];

  /// Combien de sortes sont dans [group].
  int countOf(NoticeGroup group) => kinds.where(group.has).length;

  /// Met [kinds] dans [group], ou les en sort.
  void choose(NoticeGroup group, Iterable<NoticeKind> kinds, bool on) =>
      change(group.copyWith(kinds: {
        ...group.kinds,
        for (final kind in kinds) kind.kind: on,
      }));

  /// Met [person] dans [group].
  void add(NoticeGroup group, AccountRef person) =>
      change(group.copyWith(members: [...group.members, person.id]));

  /// Sort [person] du groupe affiché. Personne ne reste sans groupe : on
  /// retourne dans celui par défaut.
  void remove(AccountRef person) {
    final home = _data?.groups.where((group) => group.isDefault).firstOrNull;
    if (home != null) _move(person.id, home);
  }

  /// Le groupe de [person].
  NoticeGroup? groupOf(AccountRef person) => _data?.groups
      .where((group) => group.members.contains(person.id))
      .firstOrNull;

  /// Change le groupe affiché. Une personne n'est que dans un groupe, et un
  /// seul est celui par défaut : les autres groupes suivent à l'écran comme au
  /// serveur.
  void change(NoticeGroup changed) {
    final data = _data;
    if (data == null) return;
    _selected = changed.id;
    _data = NoticeGroups(
      people: data.people,
      kinds: data.kinds,
      groups: [
        for (final other in data.groups)
          if (other.id == changed.id)
            changed
          else
            other.copyWith(
              isDefault: other.isDefault && !changed.isDefault,
              members: [
                for (final id in other.members)
                  if (!changed.members.contains(id)) id,
              ],
            ),
      ],
    );
    _notify();
    _saves.push(changed);
  }

  /// Met quelqu'un dans [target] sans quitter le groupe qu'on règle.
  void _move(int person, NoticeGroup target) {
    final shown = _selected ?? group?.id;
    change(target.copyWith(members: [...target.members, person]));
    _selected = shown;
    _notify();
  }

  /// Crée un groupe et l'affiche, prêt à être nommé : vide, ou avec les mêmes
  /// notifications que [from].
  Future<void> create({NoticeGroup? from}) async {
    final known = {for (final group in _data?.groups ?? const []) group.id};
    var name = from == null
        ? tr('Nouveau groupe')
        : tr('{0} (copie)', [noticeGroupName(from.name)]);
    if (name.length > noticeGroupNameLimit) {
      name = name.substring(0, noticeGroupNameLimit);
    }
    await _structural(
      () => _api.createNoticeGroup(NoticeGroup(
        id: 0,
        name: name,
        kinds: from?.kinds ?? {for (final kind in kinds) kind.kind: false},
        nameServer: from?.nameServer,
      )),
      select: (groups) =>
          groups.where((group) => !known.contains(group.id)).firstOrNull,
      naming: true,
    );
  }

  Future<void> delete(NoticeGroup group) => _structural(
        () => _api.deleteNoticeGroup(group.id),
        select: (groups) =>
            groups.where((group) => group.isDefault).firstOrNull,
      );

  Future<void> _structural(
    Future<NoticeGroups> Function() call, {
    required NoticeGroup? Function(List<NoticeGroup> groups) select,
    bool naming = false,
  }) async {
    if (_busy) return;
    _busy = true;
    _notify();
    try {
      final data = await call();
      _selected = select(data.groups)?.id ?? _selected;
      _data = data;
      _naming = naming;
    } on DioException catch (error) {
      _failed(error);
    } finally {
      _busy = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Le nom d'un groupe ; celui de départ n'en a pas au serveur, l'app le dit
/// dans sa langue.
String noticeGroupName(String name) => name.isEmpty ? tr('Tout le monde') : name;

/// La longueur que le serveur accepte.
const int noticeGroupNameLimit = 40;
