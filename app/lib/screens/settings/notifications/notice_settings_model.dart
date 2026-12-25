import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../services/api_client.dart';
import '../../../services/notices/notices.dart';
import '../widgets/settings_ui.dart' show settingsErrorText;

/// Ce qu'une page de notifications montre et change : les réglages d'un
/// compte, ou ceux d'un groupe. Les deux pages partagent leurs widgets.
abstract interface class NoticeKindsModel implements Listenable {
  List<NoticeKind> get kinds;
  NoticeLevel get level;

  /// Un exemple s'envoie à cet appareil.
  bool get canSendSample;

  /// Faux quand le groupe ne laisse pas la personne changer.
  bool get canEdit;
  NoticeChannels channelsOf(NoticeKind kind);
  void setLevel(NoticeLevel level);
  void setChannels(NoticeKind kind, NoticeChannels channels);

  /// Le titre des familles, et la phrase sous le nom de l'exemple.
  String get kindsTitle;
  String get previewCaption;
  Future<void> sendSample(NoticeKind kind);
}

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

/// Les réglages du compte.
class AccountNoticeSettings extends ChangeNotifier
    implements NoticeKindsModel {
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

  /// Faux : le serveur est d'avant la cloche partagée.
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
      _supported = await _api.supportsNotificationCenter();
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

  void change(PersonalNotices personal, {bool? custom}) {
    final settings = _settings;
    if (settings == null) return;
    _settings = settings.copyWith(
      personal: personal,
      level: personal.level ?? settings.groupLevel,
      custom: custom ?? settings.custom,
    );
    _notify();
    _saves.push(personal);
  }

  /// Reprend tout ce que dit le groupe. Le moment et les appareils restent :
  /// ils ne viennent pas de lui.
  void backToGroup() {
    final settings = _settings;
    if (settings == null) return;
    change(settings.personal.copyWith(level: () => null, overrides: const {}),
        custom: false);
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
  List<NoticeKind> get kinds => _settings?.kinds ?? const [];
  @override
  NoticeLevel get level => _settings?.level ?? NoticeLevel.balanced;
  @override
  bool get canEdit => _settings?.canAdjust ?? false;
  @override
  bool get canSendSample =>
      _settings?.devices.any((device) => device.current && device.enabled) ??
      false;
  @override
  String get kindsTitle => tr('Ce qui vous prévient');
  @override
  String get previewCaption => tr('Ce que vous recevrez');

  @override
  NoticeChannels channelsOf(NoticeKind kind) =>
      _settings?.channelsOf(kind) ?? kind.channels;

  @override
  void setLevel(NoticeLevel level) {
    final settings = _settings;
    if (settings == null) return;
    // Choisir « Essentiel » veut dire l'essentiel : les exceptions prises à
    // un autre niveau s'en vont.
    change(
        settings.personal.copyWith(level: () => level, overrides: const {}),
        custom: true);
  }

  @override
  void setChannels(NoticeKind kind, NoticeChannels channels) {
    final settings = _settings;
    if (settings == null) return;
    change(
      settings.personal.copyWith(
          overrides: {...settings.personal.overrides, kind.kind: channels}),
      custom: true,
    );
  }

  @override
  Future<void> sendSample(NoticeKind kind) =>
      sendNoticeSample(_api, kind.kind);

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
class GroupNoticeSettings extends ChangeNotifier implements NoticeKindsModel {
  GroupNoticeSettings(this._api);

  final ApiClient _api;
  NoticeGroups? _data;
  NoticeGroups? _answer;
  int? _selected;
  Object? _error;
  bool _supported = true;
  bool _busy = false;
  bool _disposed = false;

  NoticeGroups? get data => _data;
  Object? get error => _error;
  bool get supported => _supported;

  /// Une création ou une suppression est en route.
  bool get busy => _busy;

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
      _supported = await _api.supportsNotificationCenter();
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
    _notify();
  }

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
  void move(int person, NoticeGroup target) {
    final shown = _selected ?? group?.id;
    change(target.copyWith(members: [...target.members, person]));
    _selected = shown;
    _notify();
  }

  Future<void> create(String name) async {
    final known = {for (final group in _data?.groups ?? const []) group.id};
    await _structural(
      () => _api.createNoticeGroup(
          NoticeGroup(id: 0, name: name, level: NoticeLevel.balanced)),
      select: (groups) =>
          groups.where((group) => !known.contains(group.id)).firstOrNull,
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
  }) async {
    if (_busy) return;
    _busy = true;
    _notify();
    try {
      final data = await call();
      _selected = select(data.groups)?.id ?? _selected;
      _data = data;
    } on DioException catch (error) {
      _failed(error);
    } finally {
      _busy = false;
      _notify();
    }
  }

  @override
  List<NoticeKind> get kinds => _data?.kinds ?? const [];
  @override
  NoticeLevel get level => group?.level ?? NoticeLevel.balanced;
  @override
  bool get canEdit => true;
  @override
  bool get canSendSample => false;
  @override
  String get kindsTitle => tr('Ce que reçoit le groupe');
  @override
  String get previewCaption => tr('Ce que recevra le groupe');

  @override
  NoticeChannels channelsOf(NoticeKind kind) {
    final group = this.group;
    return group == null
        ? kind.channels
        : channelsFor(kind, group.level, group.overrides);
  }

  @override
  void setLevel(NoticeLevel level) {
    final group = this.group;
    if (group != null) {
      change(group.copyWith(level: level, overrides: const {}));
    }
  }

  @override
  void setChannels(NoticeKind kind, NoticeChannels channels) {
    final group = this.group;
    if (group == null) return;
    change(group.copyWith(
        overrides: {...group.overrides, kind.kind: channels}));
  }

  @override
  Future<void> sendSample(NoticeKind kind) =>
      sendNoticeSample(_api, kind.kind);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Le nom d'un groupe ; celui de départ n'en a pas au serveur, l'app le dit
/// dans sa langue.
String noticeGroupName(String name) => name.isEmpty ? tr('Tout le monde') : name;

extension NoticeLevelText on NoticeLevel {
  String get label => switch (this) {
        NoticeLevel.essential => tr('Essentiel'),
        NoticeLevel.balanced => tr('Équilibré'),
        NoticeLevel.all => tr('Tout'),
      };

  String get hint => switch (this) {
        NoticeLevel.essential =>
          tr('Seulement ce qui vous attend ou vous bloque'),
        NoticeLevel.balanced =>
          tr('Les bonnes nouvelles en plus, sans les étapes'),
        NoticeLevel.all => tr('Chaque étape, chaque série, chaque jour'),
      };
}
