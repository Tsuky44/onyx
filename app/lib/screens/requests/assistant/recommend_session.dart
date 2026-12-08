import 'package:flutter/foundation.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../services/api_client.dart';
import '../../../widgets/global/assistant/assistant_wait.dart';
import '../../lists/list_section_actions.dart' show listErrorText;

/// Un tour de la conversation avec l'assistant des demandes.
sealed class RecommendTurn {}

/// Ce que le compte a demandé.
class RecommendQuestion extends RecommendTurn {
  RecommendQuestion(this.text);

  final String text;
}

/// Ce que l'assistant recommande : quelques mots et des titres à ouvrir.
class RecommendReply extends RecommendTurn {
  RecommendReply(this.answer);

  final RecommendationAnswer answer;
}

/// La conversation de l'onglet Demandes avec l'assistant (ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).
///
/// L'assistant ne fait que recommander : ouvrir un titre ou le demander reste
/// un geste de la personne. Deux réglages accompagnent chaque demande :
/// s'en tenir au serveur, et tenir compte de ce que le compte a regardé.
class RecommendSession extends ChangeNotifier {
  RecommendSession(this.api);

  final ApiClient api;

  /// Ce que le serveur accepte d'une demande, en caractères.
  static const int maxQuestionLength = 600;

  /// Les tours que le serveur relit ; les plus anciens tombent.
  static const int _maxHistory = 12;

  final List<RecommendTurn> _turns = [];
  ListAssistantAccess _access = ListAssistantAccess.none;
  bool _serverOnly = false;
  bool _useHistory = true;
  bool _thinking = false;
  String? _error;
  bool _disposed = false;

  /// La demande qui attend que le service puisse répondre : elle part seule
  /// au bout du décompte (ADR 2026-12-08-fytroz-l-assistant-attend-son-tour).
  late final AssistantWait wait = AssistantWait(onDue: ask);

  /// Les réponses reçues : chacune dit ce qu'il reste au compte, plus
  /// sûrement qu'une relecture de l'accès partie avant elle.
  int _answers = 0;

  List<RecommendTurn> get turns => List.unmodifiable(_turns);

  /// Ce que le compte peut attendre de l'assistant : rien tant que
  /// [refreshAccess] n'a pas répondu.
  ListAssistantAccess get access => _access;

  /// Le compte a épuisé ses demandes du jour.
  bool get spent => _access.available && _access.remaining <= 0;

  /// Ne proposer que ce que le serveur a.
  bool get serverOnly => _serverOnly;

  set serverOnly(bool value) {
    if (_serverOnly == value) return;
    _serverOnly = value;
    _notify();
  }

  /// Joindre à la demande les derniers titres que le compte a regardés.
  /// Faux, rien de lui ne sort du serveur.
  bool get useHistory => _useHistory;

  set useHistory(bool value) {
    if (_useHistory == value) return;
    _useHistory = value;
    _notify();
  }

  /// La réponse est attendue.
  bool get thinking => _thinking;

  /// Pourquoi la dernière demande est restée sans réponse ; [retry] la repose.
  String? get error => _error;

  /// Demande au serveur s'il recommande, si l'assistant est ouvert au compte
  /// et ce qu'il lui reste pour aujourd'hui. Sans réponse, ce qu'on savait
  /// reste.
  Future<void> refreshAccess() async {
    final server = api.baseUrl;
    final answers = _answers;
    try {
      final access = await api.supportsRecommendations()
          ? await api.getListAssistantAccess()
          : ListAssistantAccess.none;
      // Une réponse arrivée après un changement de serveur n'est pas la
      // sienne.
      if (_disposed || server != api.baseUrl) return;
      // Une réponse arrivée entre-temps a déjà dit ce qu'il reste.
      if (answers != _answers && access.available) return;
      _access = access;
      _notify();
    } catch (error) {
      debugPrint('RecommendSession: access unknown: $error');
    }
  }

  /// Pose [text] à l'assistant, à la suite de la conversation.
  Future<void> ask(String text) async {
    final question = text.trim();
    if (question.isEmpty || _thinking) return;
    // Le service n'accepte rien avant la fin du décompte : la demande
    // retouchée prend la place de celle qui attend.
    if (wait.active) {
      wait.edit(question);
      return;
    }
    // Une demande restée sans réponse cède la place à la nouvelle : le
    // serveur attend que les tours alternent.
    if (_error != null && _turns.lastOrNull is RecommendQuestion) {
      _turns.removeLast();
    }
    _turns.add(RecommendQuestion(question));
    await _send();
  }

  /// Repose la dernière demande, restée sans réponse.
  Future<void> retry() async {
    if (_thinking || wait.active) return;
    if (_turns.lastOrNull is! RecommendQuestion) return;
    await _send();
  }

  Future<void> _send() async {
    _thinking = true;
    _error = null;
    _notify();
    try {
      final answer = await api.askRecommendations(
        _history(),
        serverOnly: _serverOnly,
        useHistory: _useHistory,
      );
      if (_disposed) return;
      _turns.add(RecommendReply(answer));
      _answers++;
      if (_access.available) {
        _access = ListAssistantAccess(
          available: true,
          dailyLimit: _access.dailyLimit,
          remaining: answer.remaining,
        );
      }
    } catch (error) {
      debugPrint('RecommendSession: no answer: $error');
      final retryAfter = assistantRetryAfter(error);
      final last = _turns.lastOrNull;
      if (retryAfter != null && last is RecommendQuestion && !_disposed) {
        // Trop tôt pour le service : la demande quitte la conversation et
        // attend dans le champ, où elle se retouche jusqu'à son départ.
        _turns.removeLast();
        wait.start(last.text, retryAfter);
      } else {
        _error = listErrorText(error,
            tr('L’assistant n’a pas répondu. Réessayez dans un instant.'));
      }
    } finally {
      _thinking = false;
      _notify();
    }
  }

  List<Map<String, String>> _history() {
    final messages = <Map<String, String>>[
      for (final turn in _turns)
        switch (turn) {
          RecommendQuestion(:final text) => {'role': 'user', 'content': text},
          RecommendReply(:final answer) => {
              'role': 'assistant',
              'content': answer.context,
            },
        },
    ]..removeWhere((message) => message['content']!.isEmpty);
    return messages.length <= _maxHistory
        ? messages
        : messages.sublist(messages.length - _maxHistory);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    wait.dispose();
    super.dispose();
  }
}
