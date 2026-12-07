import 'dart:async';

import 'package:flutter/foundation.dart';

import 'away_from_screen.dart';
import 'sleep_detector.dart';

/// Ferme un lecteur que personne ne regarde plus, et recale celui qu'on
/// retrouve après une courte veille.
///
/// Les pannes d'origine, sur un lecteur resté ouvert :
/// - **Fire TV en pause, télé éteinte.** L'app reste à l'écran et bat toutes
///   les quinze secondes : le téléphone proposait « Reprendre depuis Fire TV »
///   des heures plus tard. Au rallumage, le lecteur était sur un épisode
///   repris entre-temps ailleurs.
/// - **Mac refermé en pleine lecture.** Au réveil, le lecteur repartait de sa
///   position d'avant et l'écrivait sur le serveur, par-dessus l'épisode
///   regardé entre-temps sur un autre appareil.
///
/// [PlayerAwayGuard] ne voit aucun des deux : l'app n'y quitte pas l'écran.
///
/// Règle choisie par l'utilisateur : **au bout de [longPause] sans regarder,
/// le lecteur se ferme et l'app revient à l'accueil** — « Continuer à
/// regarder » reprend ensuite là où l'on s'était arrêté. Une veille compte
/// comme une pause : personne ne regardait. Une veille plus courte met en
/// pause et recale la position sur le serveur ([reconcileWithServer]).
class PlayerDozeGuard {
  PlayerDozeGuard({
    required this.enabled,
    required this.isPaused,
    required this.pause,
    required this.leave,
    required this.reconcile,
    required this.apply,
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        _sleep = SleepDetector(now: now);

  /// Ce qu'une pause dure avant que le lecteur ne se ferme. Choisi par
  /// l'utilisateur ; le serveur cesse de proposer la lecture au même moment
  /// (`remotePauseForgottenAfter`).
  static const longPause = Duration(minutes: 15);

  /// Le rythme des relevés, bien sous [SleepDetector.sleptAfter].
  static const checkEvery = Duration(seconds: 10);

  /// Ce que le serveur a le temps de répondre au réveil : le réseau d'un Mac
  /// n'est pas toujours revenu, et le lecteur reste alors où il était.
  static const reconcileTimeout = Duration(seconds: 5);

  /// Le garde agit-il en ce moment ? Pas pendant « Regarder ensemble ».
  final bool Function() enabled;
  final bool Function() isPaused;

  /// Met la lecture en pause, voulue comme telle.
  final VoidCallback pause;

  /// Ferme le lecteur et revient à l'accueil. [keepPosition] : la position
  /// d'ici est encore la bonne et part au serveur. Au sortir d'une veille,
  /// elle date d'avant et ne s'écrit pas.
  final Future<void> Function({required bool keepPosition}) leave;

  /// Ce que le serveur dit de la position d'ici.
  final Future<AwayVerdict> Function() reconcile;
  final Future<void> Function(AwayVerdict verdict) apply;

  final DateTime Function() _now;
  final SleepDetector _sleep;

  Timer? _timer;
  DateTime? _pausedSince;

  /// Le garde ferme le lecteur, ou le recale : un relevé ne s'y ajoute pas.
  bool _acting = false;

  void attach() {
    _timer?.cancel();
    _sleep.slept();
    _timer = Timer.periodic(checkEvery, (_) => check());
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  @visibleForTesting
  void check() {
    final slept = _sleep.slept();
    if (_acting) return;
    if (!enabled()) {
      _pausedSince = null;
      return;
    }
    final now = _now();
    if (!slept && !isPaused()) {
      _pausedSince = null;
      return;
    }
    // Endormi en pleine lecture, personne ne regardait depuis la veille.
    final since = _pausedSince ??= slept ? now.subtract(_sleep.lastGap) : now;
    if (now.difference(since) >= longPause) {
      _acting = true;
      unawaited(leave(keepPosition: !slept));
    } else if (slept) {
      unawaited(_recalibrate());
    }
  }

  /// Réveillé avant la fin de [longPause] : quelqu'un est sans doute devant.
  /// La position affichée devient celle du serveur, ou le lecteur se ferme si
  /// le média a été fini ailleurs.
  Future<void> _recalibrate() async {
    _acting = true;
    try {
      pause();
      final verdict = await reconcile()
          .timeout(reconcileTimeout, onTimeout: () => const StayHere());
      await apply(verdict);
    } finally {
      _acting = false;
    }
  }
}
