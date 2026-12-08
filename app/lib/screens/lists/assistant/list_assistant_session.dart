import 'package:flutter/foundation.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/watch_list.dart';
import '../../../providers/watch_lists_provider.dart';
import '../../../widgets/global/assistant/assistant_wait.dart';
import '../list_section_actions.dart' show listErrorText;

/// Un tour de la conversation avec l'assistant de liste.
sealed class AssistantTurn {}

/// Ce que le compte a demandé.
class AssistantQuestion extends AssistantTurn {
  AssistantQuestion(this.text);

  final String text;
}

/// Ce que l'assistant a répondu : quelques mots et des titres à cocher. Rien
/// n'est dans la liste tant que [added] est nul.
class AssistantProposal extends AssistantTurn {
  AssistantProposal(this.answer)
      : selected = {
          for (final title in answer.titles)
            if (!title.inList) title.key,
        };

  final ListAssistantAnswer answer;

  /// Les titres cochés, par [ListAssistantTitle.key].
  final Set<String> selected;

  /// Ce que l'ajout a créé, une fois fait : de quoi l'annuler.
  WatchListAddition? added;

  /// Les films absents du serveur que cet ajout a mis dans la liste, tant
  /// qu'ils n'ont pas été demandés.
  List<ListAssistantTitle> toRequest = const [];

  /// Un ajout ou une annulation est en route.
  bool busy = false;

  /// Les saisons cochées remplacent la série entière que la liste contient
  /// déjà : sans cela, la série resterait en double à côté d'elles.
  bool replaceSeries = true;

  /// Les séries entières que l'ajout retirerait : celles dont une saison est
  /// cochée, par leur titre.
  List<String> get seriesToReplace => {
        for (final title in chosen)
          if (title.replacesSeries) title.tmdbId: title.title,
      }.values.toList();

  bool get isApplied => added != null;

  /// Les titres qu'on peut encore cocher : ceux que la liste n'a pas.
  Iterable<ListAssistantTitle> get choosable =>
      answer.titles.where((title) => !title.inList);

  Iterable<ListAssistantTitle> get chosen =>
      choosable.where((title) => selected.contains(title.key));
}

/// La conversation d'une liste avec son assistant (ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste).
///
/// L'assistant ne fait que proposer : c'est [apply] qui écrit, avec les seuls
/// titres cochés, et [undo] défait exactement ce que cet ajout a créé. Chaque
/// réponse remplace la précédente : seule la dernière proposition se coche.
class ListAssistantSession extends ChangeNotifier {
  ListAssistantSession({required this.listId, required this.provider});

  final int listId;
  final WatchListsProvider provider;

  /// Ce que le serveur accepte d'une demande, en caractères.
  static const int maxQuestionLength = 600;

  /// Les tours que le serveur relit ; les plus anciens tombent.
  static const int _maxHistory = 12;

  /// La demande qui attend que le service puisse répondre : elle part seule
  /// au bout du décompte (ADR 2026-12-08-fytroz-l-assistant-attend-son-tour).
  late final AssistantWait wait = AssistantWait(onDue: ask);

  final List<AssistantTurn> _turns = [];
  bool _thinking = false;
  String? _error;
  bool _disposed = false;

  List<AssistantTurn> get turns => List.unmodifiable(_turns);

  /// La réponse est attendue.
  bool get thinking => _thinking;

  /// Pourquoi la dernière demande est restée sans réponse ; [retry] la repose.
  String? get error => _error;

  /// Vrai pour la proposition qui se coche encore : la dernière.
  bool isCurrent(AssistantProposal proposal) =>
      _turns.whereType<AssistantProposal>().lastOrNull == proposal;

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
    if (_error != null && _turns.lastOrNull is AssistantQuestion) {
      _turns.removeLast();
    }
    _turns.add(AssistantQuestion(question));
    await _send();
  }

  /// Repose la dernière demande, restée sans réponse.
  Future<void> retry() async {
    if (_thinking || wait.active) return;
    if (_turns.lastOrNull is! AssistantQuestion) return;
    await _send();
  }

  Future<void> _send() async {
    _thinking = true;
    _error = null;
    _notify();
    try {
      final answer =
          await provider.apiClient.askListAssistant(listId, _history());
      if (_disposed) return;
      _turns.add(AssistantProposal(answer));
      provider.noteAssistantRemaining(answer.remaining);
    } catch (error) {
      debugPrint('ListAssistantSession: no answer: $error');
      final retryAfter = assistantRetryAfter(error);
      final last = _turns.lastOrNull;
      if (retryAfter != null && last is AssistantQuestion && !_disposed) {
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
          AssistantQuestion(:final text) => {'role': 'user', 'content': text},
          AssistantProposal(:final answer) => {
              'role': 'assistant',
              'content': answer.context,
            },
        },
    ]..removeWhere((message) => message['content']!.isEmpty);
    return messages.length <= _maxHistory
        ? messages
        : messages.sublist(messages.length - _maxHistory);
  }

  void toggle(AssistantProposal proposal, ListAssistantTitle title) {
    if (proposal.isApplied || title.inList) return;
    if (!proposal.selected.remove(title.key)) proposal.selected.add(title.key);
    _notify();
  }

  /// Coche tous les titres de la proposition, ou n'en laisse aucun.
  void selectAll(AssistantProposal proposal, {required bool selected}) {
    if (proposal.isApplied) return;
    proposal.selected.clear();
    if (selected) {
      proposal.selected.addAll(proposal.choosable.map((title) => title.key));
    }
    _notify();
  }

  /// Ajoute les titres cochés à la liste, rangés dans leurs catégories. Rend
  /// la phrase de l'échec, ou null quand c'est fait.
  Future<String?> apply(AssistantProposal proposal) async {
    if (proposal.busy || proposal.isApplied) return null;
    final sections = <String, List<ListableTitle>>{};
    final absent = <ListAssistantTitle>[];
    for (final section in proposal.answer.sections) {
      for (final title in section.titles) {
        if (title.inList || !proposal.selected.contains(title.key)) continue;
        sections.putIfAbsent(section.name, () => []).add(title.toListable());
        if (!title.isOnServer && title.mediaType == WatchListMediaType.movie) {
          absent.add(title);
        }
      }
    }
    if (sections.isEmpty) return null;
    proposal.busy = true;
    _notify();
    try {
      proposal.added = await provider.addBatch(listId, sections,
          replaceSeries:
              proposal.replaceSeries && proposal.seriesToReplace.isNotEmpty);
      proposal.toRequest = absent;
      return null;
    } catch (error) {
      debugPrint('ListAssistantSession: batch refused: $error');
      return listErrorText(error, tr('Impossible d’ajouter ces titres.'));
    } finally {
      proposal.busy = false;
      _notify();
    }
  }

  /// Retire de la liste ce que [apply] y a mis, et rien d'autre.
  Future<String?> undo(AssistantProposal proposal) async {
    final added = proposal.added;
    if (proposal.busy || added == null) return null;
    proposal.busy = true;
    _notify();
    try {
      await provider.undoBatch(listId, added);
      proposal.added = null;
      proposal.toRequest = const [];
      return null;
    } catch (error) {
      debugPrint('ListAssistantSession: undo refused: $error');
      return listErrorText(error, tr('Impossible d’annuler cet ajout.'));
    } finally {
      proposal.busy = false;
      _notify();
    }
  }

  /// Les films absents ont été demandés : le bouton n'a plus lieu d'être.
  void markRequested(AssistantProposal proposal) {
    proposal.toRequest = const [];
    _notify();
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
