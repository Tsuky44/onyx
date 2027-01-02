import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx_push/onyx_push.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../models/media.dart';
import '../models/media_request.dart';
import '../models/my_request.dart';
import '../models/password_reset.dart';
import '../models/server_notice.dart';
import '../providers/auth_provider.dart';
import '../providers/retro_provider.dart';
import '../screens/auth/new_password_screen.dart';
import '../screens/lists/list_detail_screen.dart';
import '../screens/requests/my_requests_screen.dart';
import '../screens/requests/request_detail_launch.dart';
import '../screens/requests/widgets/request_moderation_dialogs.dart';
import '../screens/retro/retro_screen.dart';
import '../screens/settings/pages/my_notifications_page.dart';
import '../screens/settings/settings_sections.dart';
import '../services/api_client.dart';
import '../services/notices/notices.dart';
import '../services/signed_out_accounts.dart';
import 'detail_flight.dart';
import 'home_return.dart';
import 'play_link.dart';
import 'settings_navigation.dart';
import 'shell_navigator.dart';

/// Ce qu'une notification demande d'ouvrir, d'où qu'elle vienne : la cloche,
/// ou le téléphone fermé.
class NoticeTarget {
  const NoticeTarget({
    required this.route,
    this.accountId,
    this.action = NoticeAction.open,
    this.title = '',
    this.thread = '',
    this.mediaType = '',
    this.tmdbId = 0,
    this.posterPath,
    this.requestIds = const [],
  });

  /// `title`, `list:12`, `devices`… : les noms de `notify/notice.go`.
  final String route;

  /// Le compte du carnet qui l'a reçue ; null : celui qui est à l'écran.
  final String? accountId;
  final String action;
  final String title;
  final String thread;
  final String mediaType;
  final int tmdbId;
  final String? posterPath;
  final List<int> requestIds;

  factory NoticeTarget.of(ServerNotice notice, {String? action}) =>
      NoticeTarget(
        route: notice.route,
        action: action ?? NoticeAction.open,
        title: notice.mediaTitle.isEmpty ? notice.title : notice.mediaTitle,
        thread: notice.thread,
        mediaType: notice.mediaType,
        tmdbId: notice.tmdbId,
        posterPath: notice.posterPath,
        requestIds: notice.requestIds,
      );

  factory NoticeTarget.ofTap(PushTap tap) => NoticeTarget(
        route: tap.route,
        accountId: tap.account,
        action: tap.action.isEmpty ? NoticeAction.open : tap.action,
        title: tap.title,
        thread: tap.thread,
        mediaType: tap.mediaType,
        tmdbId: tap.tmdbId,
        posterPath: tap.posterPath,
      );
}

/// Ouvre l'écran d'une notification, ou fait ce que son bouton demande.
///
/// Une notification du téléphone peut avoir lancé l'app, et viser un autre
/// serveur que celui qui est à l'écran : la demande attend la session, puis
/// bascule. Un identifiant ne veut rien dire ailleurs (ADR-0013).
class NoticeOpener {
  NoticeOpener({required this.auth, required this.navigatorKey}) {
    auth.addListener(_tryOpen);
  }

  final AuthProvider auth;
  final GlobalKey<NavigatorState> navigatorKey;

  /// La route d'un nouveau mot de passe, suivie de « :jeton »
  /// (`handlers/password_reset.go`).
  static const _passwordReset = 'password_reset:';

  NoticeTarget? _pending;
  PasswordResetLink? _reset;
  bool _opening = false;

  void open(NoticeTarget target) {
    if (target.route.startsWith(_passwordReset)) {
      unawaited(_openReset(target));
      return;
    }
    _pending = target;
    unawaited(_tryOpen());
  }

  /// Relit la notification du système que l'on vient de toucher, s'il y en a
  /// une.
  Future<void> takeTap(OnyxPush push) async {
    final tap = await push.takeTap();
    if (tap != null) open(NoticeTarget.ofTap(tap));
  }

  /// Ouvre l'écran du nouveau mot de passe, session ou non : qui l'a oublié
  /// n'en a justement pas.
  void openPasswordReset(PasswordResetLink link) {
    _reset = link;
    unawaited(_tryOpen());
  }

  /// Le message ne dit que le compte : son adresse est au carnet, ou parmi ceux
  /// qui se sont déconnectés.
  Future<void> _openReset(NoticeTarget target) async {
    final servers = auth.apiClient.servers;
    await servers.load();
    final id = target.accountId ?? '';
    final account =
        servers.accountById(id) ?? await SignedOutAccounts.find(id);
    if (account == null) {
      Notices.confirm(
        tr('Cet appareil ne connaît plus ce compte. Demandez un lien à '
            'l’administrateur.'),
        error: true,
      );
      return;
    }
    openPasswordReset(PasswordResetLink(
      serverUrl: account.url,
      token: target.route.substring(_passwordReset.length),
    ));
  }

  Future<void> _tryOpen() async {
    if (auth.isInitializing) return;
    if (_reset case final link?) {
      _reset = null;
      await WidgetsBinding.instance.endOfFrame;
      final navigator = navigatorKey.currentState
        ?..popUntil((route) => route.isFirst);
      unawaited(navigator?.push(MaterialPageRoute<void>(
          builder: (_) => NewPasswordScreen(link: link))));
      return;
    }
    final target = _pending;
    if (target == null || _opening) return;
    if (!auth.isAuthenticated) return;
    _opening = true;
    _pending = null;
    try {
      final account = target.accountId;
      if (account != null && account != auth.activeServer?.id) {
        // Compte retiré depuis, ou serveur muet : l'app reste où elle est.
        if (!await auth.switchServer(account)) return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (account != null) {
        // Venue du téléphone : une fiche ou un lecteur ouvert cède la place.
        navigatorKey.currentState?.popUntil((route) => route.isFirst);
        shellNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      }
      final context =
          shellNavigatorKey.currentContext ?? navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      await _perform(context, target);
    } finally {
      _opening = false;
    }
  }

  Future<void> _perform(BuildContext context, NoticeTarget target) =>
      switch (target.action) {
        NoticeAction.approve =>
          decideRequest(context, target, RequestModeration.approve),
        NoticeAction.decline =>
          decideRequest(context, target, RequestModeration.decline),
        _ => _show(context, target),
      };

  Future<void> _show(BuildContext context, NoticeTarget target) async {
    final (name, argument) = switch (target.route.split(':')) {
      [final name, final id] => (name, int.tryParse(id) ?? 0),
      _ => (target.route, 0),
    };
    Future<void> push(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    switch (name) {
      case 'title' when target.tmdbId > 0:
        await _openTitle(context, target);
      case 'tonight'
          when target.action == NoticeAction.watch && target.tmdbId > 0:
        await _openTitle(context, target);
      case 'my_requests':
        await push(const MyRequestsScreen());
      case 'all_requests':
        await push(const MyRequestsScreen(everyone: true));
      case 'list' when argument > 0:
        await push(ListDetailScreen(listId: argument));
      case 'retro':
        final year = context.read<RetroProvider>().status?.year;
        if (year != null) await RetroScreen.open(context, year);
      case 'child' when argument > 0:
        openSettings(context, section: SettingsSections.child(argument));
      case 'devices' || 'account' || 'shares':
        openSettings(context, section: SettingsSections.account);
      case 'access':
        openSettings(context, section: SettingsSections.access);
      case 'storage':
        openSettings(context, section: SettingsSections.storage);
      case 'review':
        openSettings(context, section: SettingsSections.library);
      case 'companion':
        openSettings(context, section: SettingsSections.integrations);
      case 'activity':
        openSettings(context, section: SettingsSections.dashboard);
      case 'settings':
        await openMyNotifications(context);
      default:
        // L'accueil, l'idée du soir qui y est, et ce qu'un serveur plus récent
        // nommerait autrement.
        HomeReturn.request();
    }
  }

  /// La fiche du titre s'il est dans la bibliothèque, celle de sa demande
  /// sinon.
  Future<void> _openTitle(BuildContext context, NoticeTarget target) async {
    final api = context.read<ApiClient>();
    final show = target.mediaType == 'tv';
    final type = show ? MediaType.show : MediaType.movie;
    int? id;
    try {
      final index = await api.getLibraryTmdbIndex();
      id = (show ? index.shows : index.movies)[target.tmdbId];
    } on DioException catch (error) {
      // La fiche de demande dit elle-même si le serveur ne répond pas.
      debugPrint('NoticeOpener: index illisible (${error.type.name})');
    }
    if (!context.mounted) return;
    if (id == null) {
      return openRequestDetail(
        context,
        RequestMediaItem(
          id: target.tmdbId,
          mediaType: show ? RequestMediaType.tv : RequestMediaType.movie,
          title: '',
          overview: '',
          posterPath: target.posterPath,
          backdropPath: null,
          releaseDate: null,
          rating: 0,
          status: RequestMediaStatus.pending,
        ),
        measureCard: false,
      );
    }
    if (target.action == NoticeAction.watch) {
      await Navigator.of(context).push(PlayLink.routeFor(type, id));
      return;
    }
    await openMediaDetail(
      context,
      Media(
        id: id,
        type: type,
        title: '',
        duration: 0,
        tmdbId: target.tmdbId,
        createdAt: DateTime.now(),
      ),
      measureCard: false,
    );
  }

  /// Accepte ou refuse la demande d'une notification. [reason] : le motif déjà
  /// tapé dans la cloche ; sinon il se demande. Rend vrai quand c'est fait.
  static Future<bool> decideRequest(
    BuildContext context,
    NoticeTarget target,
    RequestModeration action, {
    String? reason,
  }) async {
    if (action == RequestModeration.decline && reason == null) {
      reason = await askDeclineReason(context, target.title);
      if (reason == null || !context.mounted) return false;
    }
    final api = context.read<ApiClient>();
    try {
      var ids = target.requestIds;
      if (ids.isEmpty) {
        // Le message du téléphone n'a que le fil : la cloche a les lignes.
        final bell = await api.getServerBell();
        ids = bell.items
                .where((notice) => notice.thread == target.thread)
                .firstOrNull
                ?.requestIds ??
            const [];
      }
      if (ids.isEmpty) {
        Notices.confirm(tr('Cette demande n’attend plus de décision.'),
            tone: NoticeTone.info);
        return false;
      }
      await api.moderateRequests(ids, action, reason: reason);
      Notices.confirm(action == RequestModeration.approve
          ? tr('Demande approuvée.')
          : tr('Demande refusée.'));
      return true;
    } on DioException catch (error) {
      final data = error.response?.data;
      Notices.confirm(
        data is Map && data['error'] is String
            ? data['error'] as String
            : tr('Le service de demandes n’a pas pris la décision.'),
        error: true,
      );
      return false;
    }
  }

  void dispose() => auth.removeListener(_tryOpen);
}
