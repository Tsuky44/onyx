import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/tr.dart';
import '../player_presence.dart';
import 'notice.dart';
import 'notice_anchor.dart';
import 'notice_history_store.dart';

export 'notice.dart' show NoticeTone;

/// Les messages de l'app, par un seul chemin (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
///
/// Deux sortes, et seulement deux :
///  * [confirm] répond à un geste (« 22 épisodes marqués vus », « Ajouté à
///    Ma liste », un échec) : une bulle naît de ce qu'on vient de toucher,
///    vit quelques secondes et s'en va. Elle ne va pas dans la cloche.
///  * [announce] dit ce qui arrive sans geste (un média demandé est là, la
///    télé ne répond plus) : la carte file dans la cloche de la barre du
///    haut, qui en garde l'historique.
///
/// Rien ne se pose jamais sur un film : tant qu'un lecteur est ouvert
/// ([PlayerPresence]), tout attend, et ce qui reste à dire arrive à la
/// fermeture.
abstract final class Notices {
  /// Répond à un geste. [anchor] : le widget du geste quand on le tient
  /// (sinon le dernier appui, ou le focus, voir [NoticeAnchor]). [error] :
  /// un échec, en rouge. Six secondes avec une action (ADR-0160 §6), quatre
  /// sinon, sauf [duration]. Rend de quoi la replier avant l'heure
  /// ([dismiss]).
  static int confirm(
    String message, {
    BuildContext? anchor,
    String? detail,
    bool error = false,
    NoticeTone? tone,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) =>
      NoticeCenter.instance.confirm(
        Notice(
          message: message,
          detail: detail,
          tone: tone ?? (error ? NoticeTone.error : NoticeTone.success),
          actionLabel: actionLabel,
          onAction: onAction,
        ),
        anchor: anchor,
        duration: duration,
      );

  /// Dit ce qui arrive sans geste, et le range dans la cloche. [onOpen] :
  /// ce que fait sa ligne touchée dans la cloche, tant que l'app tourne.
  static void announce(
    String message, {
    String? detail,
    NoticeTone tone = NoticeTone.info,
    String? actionLabel,
    VoidCallback? onAction,
    VoidCallback? onOpen,
  }) =>
      NoticeCenter.instance.announce(
        Notice(
          message: message,
          detail: detail,
          tone: tone,
          actionLabel: actionLabel,
          onAction: onAction,
        ),
        onOpen: onOpen,
      );

  /// Replie la bulle [id] si elle est encore là : une attente (« Demande de
  /// 12 titres en cours… ») qui a reçu sa réponse.
  static void dismiss(int id) => NoticeCenter.instance.dismiss(id);
}

/// L'état des messages : la bulle du moment, l'annonce qui vole vers la
/// cloche, l'historique, et ce qui attend la fin d'une lecture.
///
/// Ne dessine rien : `NoticeLayer` et `NoticeBell` le lisent.
class NoticeCenter extends ChangeNotifier {
  NoticeCenter({
    DateTime Function()? clock,
    ValueListenable<bool>? playerOpen,
    NoticeHistoryStore? store,
  })  : _clock = clock ?? DateTime.now,
        _playerOpen = playerOpen ?? PlayerPresence.open,
        _store = store ?? const PrefsNoticeHistoryStore() {
    _suspended = _playerOpen.value;
    _playerOpen.addListener(_onPlayer);
  }

  /// Celui de l'app. Un test en pose un autre.
  static NoticeCenter instance = NoticeCenter();

  final DateTime Function() _clock;
  final ValueListenable<bool> _playerOpen;
  final NoticeHistoryStore _store;

  static const Duration shortLife = Duration(seconds: 4);
  static const Duration undoLife = Duration(seconds: 6);

  /// Une réponse retenue pendant une lecture n'est dite à la fermeture que
  /// si elle est plus jeune que cela : « Annuler » sous un film fini il y a
  /// une heure n'a plus de sens.
  static const Duration heldFor = Duration(seconds: 10);

  /// Deux annonces identiques à moins de cela n'en font qu'une : la session
  /// distante peut répéter la même perte.
  static const Duration repeatWindow = Duration(seconds: 5);

  static const int historyLimit = 60;
  static const Duration historyAge = Duration(days: 14);

  /// Au-delà, les annonces en attente de leur vol se résument en une.
  static const int flightQueueLimit = 3;

  int _seq = 0;
  bool _suspended = false;
  bool _disposed = false;
  NoticeConfirmation? _confirmation;
  NoticeFlight? _flight;
  final List<NoticeFlight> _flights = [];
  final List<NoticeConfirmation> _held = [];
  final List<Notice> _heldAnnouncements = [];
  List<NoticeEntry> _history = const [];
  String? _account;
  int _landings = 0;

  /// La bulle à dessiner, ou nulle.
  NoticeConfirmation? get confirmation => _confirmation;

  /// L'annonce qui vole vers la cloche, ou nulle.
  NoticeFlight? get flight => _flight;

  /// Un lecteur est ouvert : rien ne se dessine.
  bool get suspended => _suspended;

  /// Les lignes de la cloche, la plus récente d'abord.
  List<NoticeEntry> get history => _history;
  int get unread => _history.where((entry) => !entry.read).length;

  /// Augmente à chaque annonce arrivée dans la cloche : elle oscille.
  int get landings => _landings;

  int confirm(Notice notice, {BuildContext? anchor, Duration? duration}) {
    final now = _clock();
    final life =
        duration ?? (notice.hasAction ? undoLife : shortLife);
    if (_suspended) {
      // Un échec ne se perd pas sous le film : il va dans la cloche.
      if (notice.tone == NoticeTone.error) {
        announce(notice);
        return ++_seq;
      }
      _held.add(NoticeConfirmation(
          id: ++_seq, notice: notice, anchor: null, at: now, duration: life));
      return _seq;
    }
    _confirmation = NoticeConfirmation(
      id: ++_seq,
      notice: notice,
      anchor: NoticeAnchor.resolve(context: anchor, now: now),
      at: now,
      duration: life,
    );
    notifyListeners();
    return _seq;
  }

  /// Replie la bulle [id], à l'écran ou retenue sous un lecteur ; une autre
  /// qui l'a remplacée reste.
  void dismiss(int id) {
    _held.removeWhere((held) => held.id == id);
    if (_confirmation?.id != id) return;
    _confirmation = null;
    notifyListeners();
  }

  void announce(Notice notice, {VoidCallback? onOpen}) {
    final now = _clock();
    final last = _history.isEmpty ? null : _history.first;
    if (last != null &&
        last.message == notice.message &&
        now.difference(last.at) < repeatWindow) {
      return;
    }
    final entry = NoticeEntry(
      id: '${now.microsecondsSinceEpoch}-${++_seq}',
      message: notice.message,
      detail: notice.detail,
      tone: notice.tone,
      at: now,
      onOpen: onOpen ?? notice.onAction,
    );
    _history = _trim([entry, ..._history], now);
    _persist();
    if (_suspended) {
      _heldAnnouncements.add(notice);
    } else {
      _fly(notice);
    }
    notifyListeners();
  }

  /// La bulle [id] s'est effacée.
  void confirmationDone(int id) {
    if (_confirmation?.id != id) return;
    _confirmation = null;
    notifyListeners();
  }

  /// L'annonce [id] est entrée dans la cloche (ou s'est effacée sans elle).
  void flightLanded(int id) {
    if (_flight?.id != id) return;
    _landings++;
    _flight = _flights.isEmpty ? null : _flights.removeAt(0);
    notifyListeners();
  }

  /// Le compte dont la cloche montre l'historique ; nul : aucun.
  Future<void> useAccount(String? account) async {
    if (account == _account) return;
    _account = account;
    _history = const [];
    notifyListeners();
    if (account == null) return;
    final saved = await _store.read(account);
    if (_account != account || _disposed) return;
    // Ce qui a été annoncé pendant la lecture des préférences passe devant.
    _history = _trim([..._history, ...saved], _clock());
    notifyListeners();
  }

  void markAllRead() {
    if (unread == 0) return;
    _history = [
      for (final entry in _history) entry.read ? entry : entry.copyWith(read: true),
    ];
    _persist();
    notifyListeners();
  }

  void clearHistory() {
    if (_history.isEmpty) return;
    _history = const [];
    _persist();
    notifyListeners();
  }

  void _fly(Notice notice) {
    final flight = NoticeFlight(id: ++_seq, notice: notice);
    if (_flight == null) {
      _flight = flight;
      return;
    }
    _flights.add(flight);
    if (_flights.length > flightQueueLimit) {
      final waiting = _flights.length;
      _flights
        ..clear()
        ..add(NoticeFlight(id: ++_seq, notice: _summary(waiting)));
    }
  }

  Notice _summary(int count) => Notice(
        message: tr('{0} nouvelles notifications', [count]),
        tone: NoticeTone.info,
      );

  List<NoticeEntry> _trim(List<NoticeEntry> entries, DateTime now) => [
        for (final entry in entries)
          if (now.difference(entry.at) <= historyAge) entry,
      ].take(historyLimit).toList();

  void _persist() {
    final account = _account;
    if (account == null) return;
    unawaited(_store.write(account, _history));
  }

  void _onPlayer() {
    final open = _playerOpen.value;
    if (open == _suspended) return;
    _suspended = open;
    if (open) {
      _hold();
    } else {
      _release();
    }
    // [PlayerPresence] se notifie depuis `initState` et `dispose` : redessiner
    // sur-le-champ serait un `setState` pendant une construction.
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  /// Un lecteur s'ouvre : ce qui était à l'écran attend avec le reste.
  void _hold() {
    final current = _confirmation;
    if (current != null) _held.add(current);
    _confirmation = null;
    final flying = _flight;
    if (flying != null) {
      _heldAnnouncements
        ..add(flying.notice)
        ..addAll(_flights.map((flight) => flight.notice));
    }
    _flight = null;
    _flights.clear();
  }

  /// Le lecteur se ferme : la dernière réponse encore fraîche se pose en bas
  /// de l'écran, et les annonces de la lecture volent vers la cloche, en une
  /// seule quand il y en a plusieurs.
  void _release() {
    final now = _clock();
    NoticeConfirmation? fresh;
    for (final held in _held) {
      if (now.difference(held.at) <= heldFor) fresh = held;
    }
    _held.clear();
    if (fresh != null) {
      _confirmation = NoticeConfirmation(
        id: ++_seq,
        notice: fresh.notice,
        anchor: null,
        at: now,
        duration: fresh.duration,
      );
    }
    final announced = List.of(_heldAnnouncements);
    _heldAnnouncements.clear();
    if (announced.length == 1) {
      _fly(announced.single);
    } else if (announced.length > 1) {
      _fly(Notice(
        message: tr('{0} notifications pendant ta lecture', [announced.length]),
        tone: NoticeTone.info,
      ));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _playerOpen.removeListener(_onPlayer);
    super.dispose();
  }
}
