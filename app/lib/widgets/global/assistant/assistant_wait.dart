import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

/// L'attente que le service de l'assistant impose avant sa prochaine réponse
/// (ADR 2026-12-08-fytroz-l-assistant-attend-son-tour).
///
/// Le service sans clé ne répond qu'une fois toutes les 45 secondes pour tout
/// le serveur. Une demande arrivée trop tôt n'échoue plus : elle attend ici,
/// le décompte défile, et à zéro elle part seule ([onDue]). Le texte reste
/// modifiable pendant l'attente ([edit]) ; c'est la dernière version qui
/// part.
///
/// Le décompte avance d'une seconde par tic plutôt que d'après l'horloge :
/// un téléphone qui met l'app en veille la retarde, il ne l'envoie jamais
/// trop tôt, et les tests le font avancer avec `tester.pump`.
class AssistantWait extends ChangeNotifier {
  AssistantWait({required this.onDue});

  /// Ce qui envoie la demande, à la fin du décompte.
  final void Function(String text) onDue;

  /// Au-delà, ce n'est plus l'espacement du service mais sa limite du jour :
  /// mieux vaut le dire que faire attendre une heure.
  static const Duration longest = Duration(minutes: 2);

  Timer? _timer;
  int _left = 0;
  int _total = 0;
  String _text = '';
  int _ends = 0;
  AssistantWaitEnd? _lastEnd;
  bool _disposed = false;

  /// Une demande attend son tour.
  bool get active => _timer != null;

  /// Ce qui partira à zéro.
  String get text => _text;

  /// Les secondes qu'il reste, 0 sans attente.
  int get secondsLeft => active ? _left : 0;

  /// La part de l'attente écoulée, de 0 à 1.
  double get progress =>
      !active || _total <= 0 ? 1 : (_total - _left) / _total;

  /// Combien d'attentes ont pris fin : le champ y lit qu'une demande est
  /// partie seule, et se vide.
  int get ends => _ends;

  /// Comment la dernière attente a fini.
  AssistantWaitEnd? get lastEnd => _lastEnd;

  /// Met [text] en attente pendant [wait], arrondi à la seconde supérieure.
  void start(String text, Duration wait) {
    _timer?.cancel();
    _text = text;
    _total = (wait.inMilliseconds / 1000)
        .ceil()
        .clamp(1, longest.inSeconds)
        .toInt();
    _left = _total;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _notify();
  }

  /// La demande retouchée pendant l'attente : c'est elle qui partira.
  void edit(String text) {
    if (active) _text = text;
  }

  /// Plus d'envoi automatique : le texte reste dans le champ.
  void cancel() {
    if (active) _stop(AssistantWaitEnd.cancelled);
  }

  void _tick() {
    if (_left > 1) {
      _left--;
      _notify();
      return;
    }
    final text = _text.trim();
    // Un champ vidé pendant l'attente : il n'y a plus rien à demander.
    _stop(text.isEmpty ? AssistantWaitEnd.cancelled : AssistantWaitEnd.sent);
    if (text.isNotEmpty) onDue(text);
  }

  void _stop(AssistantWaitEnd end) {
    _timer?.cancel();
    _timer = null;
    _left = 0;
    _lastEnd = end;
    _ends++;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}

enum AssistantWaitEnd { sent, cancelled }

/// L'attente qu'un refus du serveur demande, ou null quand ce refus n'est
/// pas une simple attente : le serveur la donne en secondes dans
/// `retry_after` quand le service sans clé espace ses réponses.
Duration? assistantRetryAfter(Object error) {
  if (error is! DioException) return null;
  final data = error.response?.data;
  final seconds = data is Map ? data['retry_after'] : null;
  if (seconds is! num || seconds <= 0) return null;
  final wait = Duration(milliseconds: (seconds * 1000).round());
  return wait > AssistantWait.longest ? null : wait;
}

/// Tient le champ d'une conversation et la demande en attente d'accord : le
/// texte revient dans le champ quand l'attente commence, chaque retouche
/// devient ce qui partira, et le champ se vide quand la demande part seule.
class AssistantDraftSync {
  AssistantDraftSync({required this.wait, required this.controller})
      : _ends = wait.ends,
        _active = wait.active {
    wait.addListener(_onWait);
    controller.addListener(_onText);
  }

  final AssistantWait wait;
  final TextEditingController controller;

  int _ends;
  bool _active;

  void _onWait() {
    if (wait.active && !_active) {
      final text = wait.text;
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    _active = wait.active;
    if (wait.ends != _ends) {
      _ends = wait.ends;
      if (wait.lastEnd == AssistantWaitEnd.sent) controller.clear();
    }
  }

  void _onText() {
    if (wait.active) wait.edit(controller.text);
  }

  void dispose() {
    wait.removeListener(_onWait);
    controller.removeListener(_onText);
  }
}
