import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/remote_state.dart';

/// Publie l'état du lecteur pour les télécommandes, seulement quand il change.
///
/// Il relève l'état à intervalle court plutôt que d'écouter chaque évènement
/// du lecteur : une question qui s'affiche, une piste qui change ou un
/// épisode qui arrive passent par des chemins trop nombreux pour qu'aucun ne
/// soit oublié. Le relevé est un petit objet ; une requête ne part que s'il
/// diffère du dernier publié. La position, elle, avance seule chez la
/// télécommande au rythme annoncé : seul un saut (recherche, reprise) la
/// republie. Voir docs/adr/2026-12-03-tsuky-le-telephone-pilote-la-tele.md.
class RemoteStatePublisher {
  RemoteStatePublisher({
    required this.publish,
    required this.sample,
    this.every = const Duration(milliseconds: 400),
    Stopwatch? clock,
  }) : _clock = clock ?? Stopwatch();

  /// Envoie l'état au serveur.
  final Future<void> Function(RemotePlayerState state) publish;

  /// L'état du lecteur en ce moment ; [RemotePlayerState.idle] sans lecteur.
  final RemotePlayerState Function() sample;
  final Duration every;

  /// Au-delà de cet écart avec la position attendue, c'est un saut.
  static const Duration jumpTolerance = Duration(milliseconds: 1500);

  final Stopwatch _clock;
  Timer? _timer;
  RemotePlayerState? _last;
  Duration _lastAt = Duration.zero;
  bool _sending = false;

  bool get isRunning => _timer != null;

  void start() {
    if (_timer != null) return;
    _clock.start();
    // Un nouveau départ republie : le serveur a pu redémarrer, ou garder
    // l'état d'avant une mise en arrière-plan.
    _last = null;
    _timer = Timer.periodic(every, (_) => tick());
    tick();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Relève l'état et le publie s'il a changé.
  @visibleForTesting
  void tick() {
    if (_sending) return;
    final now = sample();
    final last = _last;
    if (last != null && !changed(last, now, _clock.elapsed - _lastAt)) return;
    _sending = true;
    _last = now;
    _lastAt = _clock.elapsed;
    unawaited(publish(now).catchError((Object e) {
      // Pas de file : le prochain relevé republie l'état d'alors.
      debugPrint('RemoteState: publish: $e');
      _last = null;
    }).whenComplete(() => _sending = false));
  }

  /// [now] dit-il autre chose que [last] publié il y a [elapsed] ?
  @visibleForTesting
  static bool changed(
      RemotePlayerState last, RemotePlayerState now, Duration elapsed) {
    final a = last.toJson()..remove('position_ms');
    final b = now.toJson()..remove('position_ms');
    if (!mapEquals(_flat(a), _flat(b))) return true;
    final expected = last.position + elapsed * last.rate;
    return (now.position - expected).abs() > jumpTolerance;
  }

  /// Les listes et les objets imbriqués se comparent par leur texte.
  static Map<String, Object?> _flat(Map<String, dynamic> json) => {
        for (final e in json.entries)
          e.key: e.value is List || e.value is Map ? '${e.value}' : e.value,
      };
}
