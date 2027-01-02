import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../l10n/tr.dart';
import '../../../models/media_share.dart';
import '../../../models/otp.dart';
import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import '../widgets/settings_ui.dart' show settingsErrorText;
import 'device_kind.dart';

/// Une donnée de la page : rien tant que le serveur n'a pas répondu, puis sa
/// valeur, ou ce qui a échoué. Un échec garde la dernière valeur connue.
class AccountPart<T> {
  const AccountPart({this.value, this.error});
  final T? value;
  final String? error;
}

/// Ce que « Mon compte » montre et la sélection de ses appareils : une seule
/// source pour les cartes, la frise et le menu d'un téléviseur.
class AccountController extends ChangeNotifier {
  AccountController(this._api, {required this.canShare});

  final ApiClient _api;

  /// Sans le droit de partager, le compte n'a pas de liens : il n'en reçoit
  /// que des autres (ADR-0037 §11).
  final bool canShare;

  AccountPart<List<ConnectedDevice>> devices = const AccountPart();
  AccountPart<OtpStatus> otp = const AccountPart();
  AccountPart<EmbyLinkStatus> emby = const AccountPart();
  AccountPart<List<MediaShare>> shares = const AccountPart();

  DeviceKind? _kind;
  final Set<int> _selected = {};
  int? _hovered;
  Set<int> _revoking = const {};
  bool _syncing = false;
  bool _disposed = false;

  Future<void> load() => Future.wait([
        loadDevices(),
        loadOtp(),
        loadEmby(),
        loadShares(),
      ]);

  Future<void> loadDevices() async {
    devices = await _read(
        devices, _api.getMyDevices, tr('Impossible de charger vos appareils.'));
    final others = {for (final device in this.others) device.id};
    _selected.retainAll(others);
    if (_kind != null && countOf(_kind!) == 0) _kind = null;
    _notify();
  }

  Future<void> loadOtp() async {
    otp = await _read(otp, _api.getOtpStatus,
        tr('Impossible de lire l’état de la validation en deux étapes.'));
    _notify();
  }

  Future<void> loadEmby() async {
    emby = await _read(
        emby, _api.getEmbyLink, tr('Impossible de lire la synchro Emby.'));
    _notify();
  }

  Future<void> loadShares() async {
    if (!canShare) return;
    shares = await _read(
        shares, _api.listMediaShares, tr('Impossible de charger vos liens.'));
    _notify();
  }

  static Future<AccountPart<T>> _read<T>(
      AccountPart<T> before, Future<T> Function() read, String fallback) async {
    try {
      return AccountPart(value: await read());
    } catch (e) {
      return AccountPart(
          value: before.value, error: settingsErrorText(e, fallback));
    }
  }

  // — Les appareils

  /// Celui-ci d'abord, puis du plus récent au plus ancien.
  List<ConnectedDevice> get all {
    final list = [...?devices.value];
    list.sort((a, b) => a.isCurrent != b.isCurrent
        ? (a.isCurrent ? -1 : 1)
        : b.lastSeenAt.compareTo(a.lastSeenAt));
    return list;
  }

  List<ConnectedDevice> get shown => [
        for (final device in all)
          if (_kind == null || DeviceKind.of(device.client) == _kind) device,
      ];

  /// Ceux qu'on peut déconnecter : tous, sauf celui qu'on tient.
  List<ConnectedDevice> get others => [
        for (final device in all)
          if (!device.isCurrent) device,
      ];

  List<ConnectedDevice> get idle => [
        for (final device in others)
          if (device.isIdle) device,
      ];

  int countOf(DeviceKind kind) =>
      all.where((device) => DeviceKind.of(device.client) == kind).length;

  DeviceKind? get kind => _kind;

  /// Ce que le filtre cache n'est plus choisi : on ne déconnecte que ce qu'on
  /// voit.
  void toggleKind(DeviceKind kind) {
    _kind = _kind == kind ? null : kind;
    _selected.retainAll({for (final device in shown) device.id});
    _hovered = null;
    notifyListeners();
  }

  // — La sélection

  List<ConnectedDevice> get selected => [
        for (final device in others)
          if (_selected.contains(device.id)) device,
      ];

  bool isSelected(ConnectedDevice device) => _selected.contains(device.id);

  /// Vrai quand [group] a au moins un appareil à déconnecter et qu'ils sont
  /// tous choisis.
  bool allSelected(Iterable<ConnectedDevice> group) {
    final ids = _selectable(group);
    return ids.isNotEmpty && _selected.containsAll(ids);
  }

  Set<int> _selectable(Iterable<ConnectedDevice> group) => {
        for (final device in group)
          if (!device.isCurrent) device.id,
      };

  /// Ajoute [group] à la sélection, ou l'en retire s'il y est déjà en entier.
  void toggle(Iterable<ConnectedDevice> group) {
    if (isRevoking) return;
    final ids = _selectable(group);
    if (ids.isEmpty) return;
    _selected.containsAll(ids)
        ? _selected.removeAll(ids)
        : _selected.addAll(ids);
    notifyListeners();
  }

  /// Remplace la sélection par [group].
  void select(Iterable<ConnectedDevice> group) {
    if (isRevoking) return;
    _selected
      ..clear()
      ..addAll(_selectable(group));
    notifyListeners();
  }

  /// Choisit [group] même si le filtre en cachait une partie.
  void selectEverywhere(Iterable<ConnectedDevice> group) {
    if (isRevoking) return;
    _kind = null;
    select(group);
  }

  void clearSelection() {
    if (_selected.isEmpty) return;
    _selected.clear();
    notifyListeners();
  }

  /// L'appareil survolé, éclairé à la fois sur la frise et dans la liste.
  int? get hovered => _hovered;

  void hover(ConnectedDevice device) {
    if (_hovered == device.id) return;
    _hovered = device.id;
    notifyListeners();
  }

  void unhover(ConnectedDevice device) {
    if (_hovered != device.id) return;
    _hovered = null;
    notifyListeners();
  }

  // — La déconnexion

  bool get isRevoking => _revoking.isNotEmpty;
  bool isRevokingDevice(ConnectedDevice device) =>
      _revoking.contains(device.id);

  /// Les déconnexions menées de front. Le serveur n'en a pas pour plusieurs
  /// appareils à la fois : une par une, cinquante se feraient attendre.
  static const _parallel = 4;

  /// Ferme les sessions de [group], jamais celle de cet appareil, puis relit la
  /// liste. Rend celles qui restent ouvertes : un échec ne retient pas les
  /// autres, et une session déjà fermée entre-temps n'en est pas un.
  Future<List<ConnectedDevice>> revoke(Iterable<ConnectedDevice> group) async {
    final targets = [
      for (final device in group)
        if (!device.isCurrent) device,
    ];
    if (targets.isEmpty || isRevoking) return const [];
    _revoking = {for (final device in targets) device.id};
    notifyListeners();
    final failed = <int>{};
    for (var i = 0; i < targets.length; i += _parallel) {
      await Future.wait([
        for (final device
            in targets.sublist(i, math.min(i + _parallel, targets.length)))
          _api.revokeMyDevice(device.id).catchError((Object e) {
            debugPrint('AccountController: revoke ${device.id}: $e');
            failed.add(device.id);
          }),
      ]);
    }
    await loadDevices();
    final left = devices.error == null
        ? {for (final device in others) device.id}
        : failed;
    _revoking = const {};
    _selected.removeAll({
      for (final device in targets)
        if (!failed.contains(device.id)) device.id,
    });
    _notify();
    return [
      for (final device in targets)
        if (failed.contains(device.id) && left.contains(device.id)) device,
    ];
  }

  // — Emby et les liens

  bool get isSyncing => _syncing;

  Future<({int pulled, int pushed})> syncEmby() async {
    _syncing = true;
    notifyListeners();
    try {
      return await _api.syncEmbyNow();
    } finally {
      _syncing = false;
      await loadEmby();
    }
  }

  List<MediaShare> get activeShares => [
        for (final share in shares.value ?? const <MediaShare>[])
          if (share.isActive) share,
      ];

  Future<void> cutShare(MediaShare share) async {
    try {
      await _api.deleteMediaShare(share.id);
    } finally {
      await loadShares();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
