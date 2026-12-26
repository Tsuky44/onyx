import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import '../../models/server_notice.dart';
import '../../providers/auth_provider.dart';
import '../../tv/tv_mode.dart';
import '../../utils/app_platform.dart';
import '../api_client.dart';
import 'notice.dart';
import 'notice_kind_look.dart';
import 'notices.dart';

/// La cloche que le serveur garde pour le compte : la même sur tous ses
/// appareils (ADR 2026-12-25-fytroz-notifications-par-groupes).
///
/// Tant que l'app est vue, elle attend les changements en long-polling ; en
/// arrière-plan elle s'arrête, et relit tout au retour. Un serveur plus ancien
/// n'a pas de cloche : [supported] reste faux, et seule celle de l'appareil
/// ([NoticeCenter]) se remplit.
class ServerBellFeed extends ChangeNotifier {
  ServerBellFeed({bool? announces})
      : _announces = announces ?? !(AppPlatform.isMobile && !TvMode.detected);

  /// Celle de l'app. Un test en pose une autre.
  static ServerBellFeed instance = ServerBellFeed();

  /// Un téléphone reçoit déjà la notification du système : la redire dans
  /// l'app la montrerait deux fois.
  final bool _announces;

  /// Ce que fait une annonce touchée. Posé par `installNotices`.
  void Function(ServerNotice notice, {String? action})? onOpen;

  ApiClient? _api;
  String? _account;
  CancelToken? _cancel;
  int _generation = 0;
  bool _running = false;
  int? _revision;
  List<ServerNotice> _items = const [];
  bool _supported = false;

  List<ServerNotice> get items => _items;
  bool get supported => _supported;
  int get unread => _items.where((notice) => !notice.read).length;

  /// Suit le compte affiché et la visibilité de l'app.
  void follow(AuthProvider auth) {
    void refresh() {
      final server = auth.activeServer;
      final open = auth.isAuthenticated &&
          !auth.isOfflineSession &&
          auth.currentUser != null &&
          server != null;
      use(open ? auth.apiClient : null, open ? server.id : null);
    }

    auth.addListener(refresh);
    AppLifecycleListener(
        onShow: refresh, onResume: refresh, onHide: pause, onDetach: pause);
    refresh();
  }

  /// Écoute [account] avec [api] ; nuls : personne.
  void use(ApiClient? api, String? account) {
    if (account != _account) {
      pause();
      _account = account;
      _revision = null;
      _items = const [];
      _supported = false;
      notifyListeners();
    }
    _api = api;
    if (api == null || _running) return;
    _running = true;
    unawaited(_loop(++_generation, api));
  }

  void pause() {
    _running = false;
    _generation++;
    _cancel?.cancel();
    _cancel = null;
  }

  Future<void> _loop(int generation, ApiClient api) async {
    var backoff = const Duration(seconds: 2);
    while (generation == _generation) {
      final cancel = _cancel = CancelToken();
      try {
        if (!_supported) {
          final supported = await api.supportsNotificationCenter();
          if (generation != _generation) return;
          if (!supported) {
            _running = false;
            return;
          }
          _supported = true;
          notifyListeners();
        }
        final bell =
            await api.getServerBell(after: _revision, cancelToken: cancel);
        if (generation != _generation) return;
        backoff = const Duration(seconds: 2);
        receive(bell);
      } on Object catch (error) {
        if (generation != _generation) return;
        final status = error is DioException ? error.response?.statusCode : null;
        if (status == 401 || status == 404 || status == 405) {
          _running = false;
          return;
        }
        // Une panne passagère, ou une réponse illisible : de plus en plus
        // espacé, pour ne pas tourner à vide.
        debugPrint('ServerBellFeed: ${error.runtimeType}');
        await Future<void>.delayed(backoff);
        backoff = backoff * 2 > const Duration(seconds: 30)
            ? const Duration(seconds: 30)
            : backoff * 2;
      }
    }
  }

  /// Une nouvelle version de la cloche. La toute première ne s'annonce pas :
  /// elle dit ce qui est arrivé avant l'ouverture.
  @visibleForTesting
  void receive(ServerBell bell) {
    if (bell.revision == _revision) return;
    final first = _revision == null;
    final known = {for (final notice in _items) notice.id: notice};
    _revision = bell.revision;
    _items = bell.items;
    notifyListeners();
    if (first || !_announces) return;
    for (final notice in bell.items.reversed) {
      final before = known[notice.id];
      final changed = before == null ||
          before.kind != notice.kind ||
          before.at.isBefore(notice.at);
      if (!notice.alert || notice.read || notice.quiet || !changed) continue;
      NoticeCenter.instance.show(noticeOf(notice,
          onAction: (action) => onOpen?.call(notice, action: action)));
    }
  }

  /// Marque lues [ids], ou tout. L'écran répond tout de suite ; un échec se
  /// voit à la relecture suivante.
  Future<void> markRead([List<int>? ids]) async {
    final api = _api;
    if (api == null || !_supported) return;
    final wanted = ids?.toSet();
    final fresh = [
      for (final notice in _items)
        if (!notice.read && (wanted == null || wanted.contains(notice.id)))
          notice.id,
    ];
    if (fresh.isEmpty) return;
    _items = [
      for (final notice in _items)
        fresh.contains(notice.id) ? notice.copyWith(read: true) : notice,
    ];
    notifyListeners();
    try {
      await api.markNoticesRead(ids == null ? const [] : fresh);
    } on DioException catch (error) {
      debugPrint('ServerBellFeed: lecture non notée (${error.type.name})');
      _revision = null;
    }
  }

  @override
  void dispose() {
    pause();
    super.dispose();
  }
}

/// La carte que l'app ouverte montre pour [notice] : la même pour une vraie et
/// pour l'essai des réglages.
Notice noticeOf(ServerNotice notice, {void Function(String action)? onAction}) {
  final main = notice.actions.firstOrNull;
  return Notice(
    message: notice.title,
    detail: notice.body,
    tone: noticeKindLook(notice.kind).tone,
    imageUrl: notice.posterUrl,
    actionLabel: main?.label,
    onAction: main == null ? null : () => onAction?.call(main.id),
  );
}
