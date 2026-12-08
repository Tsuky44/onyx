import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../providers/media_requests_provider.dart';
import '../../../providers/watch_lists_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/assistant/assistant_chat.dart';
import '../../../widgets/global/assistant/assistant_countdown.dart';
import '../../../widgets/global/assistant/assistant_wait.dart';
import '../../../widgets/global/onyx_toast.dart';
import '../../requests/request_availability.dart';
import 'list_assistant_proposal.dart';
import 'list_assistant_session.dart';

/// L'assistant d'une liste : on lui décrit ce qu'on veut y mettre, il propose
/// des titres vérifiés dans le catalogue, et l'on ajoute ceux qu'on garde
/// (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste).
///
/// Il ne travaille que sur cette liste et n'y écrit rien de lui-même. Le même
/// panneau prend tout l'écran sur grand écran et une feuille de toute la
/// hauteur sur téléphone : c'est [ListAssistantHost] qui choisit (ADR
/// 2026-12-08-fytroz-l-assistant-prend-tout-l-ecran).
class ListAssistantPanel extends StatefulWidget {
  const ListAssistantPanel({
    super.key,
    required this.session,
    required this.listName,
    required this.onClose,
    this.fullScreen = false,
  });

  final ListAssistantSession session;
  final String listName;
  final VoidCallback onClose;

  /// Vrai pour la page entière du grand écran : l'en-tête prend ses marges.
  final bool fullScreen;

  @override
  State<ListAssistantPanel> createState() => _ListAssistantPanelState();
}

class _ListAssistantPanelState extends State<ListAssistantPanel> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final AssistantDraftSync _draft;
  int _seenTurns = 0;
  bool _seenThinking = false;
  bool _seenWaiting = false;

  ListAssistantSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    // Une demande qui attendait déjà son tour revient dans le champ.
    if (_session.wait.active) _input.text = _session.wait.text;
    _draft = AssistantDraftSync(wait: _session.wait, controller: _input);
    _session.addListener(_onSession);
    _session.wait.addListener(_onSession);
    _seenTurns = _session.turns.length;
    _seenWaiting = _session.wait.active;
    // Ce qu'il reste au compte a pu changer depuis l'ouverture de la liste.
    context.read<WatchListsProvider>().refreshAssistant();
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: true));
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _session.wait.removeListener(_onSession);
    _draft.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Une demande posée, mise en attente ou une réponse arrivée : la
  /// conversation descend jusqu'à elle. Une case cochée ne déplace rien.
  void _onSession() {
    final turns = _session.turns.length;
    final thinking = _session.thinking;
    final waiting = _session.wait.active;
    if (turns == _seenTurns &&
        thinking == _seenThinking &&
        waiting == _seenWaiting) {
      return;
    }
    _seenTurns = turns;
    _seenThinking = thinking;
    _seenWaiting = waiting;
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  void _toEnd({bool jump = false}) {
    if (!mounted || !_scroll.hasClients) return;
    final end = _scroll.position.maxScrollExtent;
    if (jump || AppMotion.reduced(context)) {
      _scroll.jumpTo(end);
    } else {
      _scroll.animateTo(end,
          duration: AppMotion.emphasis, curve: AppMotion.curve);
    }
  }

  void _send([String? text]) {
    final question = (text ?? _input.text).trim();
    if (question.isEmpty || _session.thinking || _session.wait.active) return;
    _input.clear();
    _session.ask(question);
  }

  Future<void> _apply(AssistantProposal proposal) async {
    final error = await _session.apply(proposal);
    if (error != null && mounted) showOnyxToast(context, error, error: true);
  }

  Future<void> _undo(AssistantProposal proposal) async {
    final error = await _session.undo(proposal);
    if (error != null && mounted) showOnyxToast(context, error, error: true);
  }

  /// Demande les films que l'ajout a mis dans la liste sans que le serveur
  /// les ait. Une série se demande depuis sa fiche : il faut y choisir ses
  /// saisons.
  Future<void> _request(AssistantProposal proposal) async {
    final requests = context.read<MediaRequestsProvider>();
    final titles = proposal.toRequest;
    var sent = 0;
    for (final title in titles) {
      try {
        await requests.request(title.toRequestItem());
        sent++;
      } catch (error) {
        debugPrint('ListAssistantPanel: request refused: $error');
      }
    }
    if (!mounted) return;
    if (sent > 0) _session.markRequested(proposal);
    final failed = titles.length - sent;
    showOnyxToast(
      context,
      failed == 0
          ? trPlural(sent, '{0} film demandé', '{0} films demandés')
          : trPlural(failed, '{0} demande a échoué', '{0} demandes ont échoué'),
      error: failed > 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final access = context.watch<WatchListsProvider>().assistant;
    final canRequest = canRequestMedia(context, listen: true);
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final turns = _session.turns;
        final spent = access.available && access.remaining <= 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              listName: widget.listName,
              onClose: widget.onClose,
              wide: widget.fullScreen,
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                children: [
                  if (turns.isEmpty)
                    AssistantColumn(
                      child: AssistantWelcome(
                        title: tr('Que mettre dans « {0} » ?',
                            [widget.listName]),
                        text: tr('Décris la liste que tu veux : une saga dans '
                            'l’ordre, un réalisateur, un thème. Je propose les '
                            'titres, rangés par catégorie, et tu gardes ceux '
                            'que tu veux.'),
                        ideas: [
                          tr('Tous les films Marvel dans l’ordre de sortie'),
                          tr('Les films du Studio Ghibli, par année'),
                          tr('Dix séries de science-fiction à ne pas manquer'),
                        ],
                        onPick: spent ? null : _send,
                      ),
                    )
                  else
                    for (final turn in turns)
                      AssistantColumn(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: switch (turn) {
                            AssistantQuestion(:final text) =>
                              AssistantQuestionBubble(text: text),
                            AssistantProposal() => _Answer(
                                proposal: turn,
                                current: _session.isCurrent(turn),
                                onToggle: (title) =>
                                    _session.toggle(turn, title),
                                onSelectAll: (selected) => _session
                                    .selectAll(turn, selected: selected),
                                onApply: () => _apply(turn),
                                onUndo: () => _undo(turn),
                                onRequest:
                                    canRequest ? () => _request(turn) : null,
                              ),
                          },
                        ),
                      ),
                  if (_session.thinking)
                    const AssistantColumn(child: AssistantThinking()),
                  AssistantColumn(child: AssistantWaiting(wait: _session.wait)),
                  if (_session.error != null)
                    AssistantColumn(
                      child: AssistantFailure(
                          message: _session.error!, onRetry: _session.retry),
                    ),
                ],
              ),
            ),
            AssistantComposer(
              controller: _input,
              wait: _session.wait,
              enabled: !_session.thinking && !spent,
              onSend: _send,
              hint: tr('Décris ce que tu veux dans cette liste'),
              maxLength: ListAssistantSession.maxQuestionLength,
              note: spent
                  ? tr('Limite du jour atteinte. Elle se remet à zéro demain.')
                  : access.available
                      ? trPlural(
                          access.remaining,
                          '{0} demande restante aujourd’hui · les titres sont '
                              'vérifiés dans le catalogue.',
                          '{0} demandes restantes aujourd’hui · les titres '
                              'sont vérifiés dans le catalogue.',
                        )
                      : tr('Les titres sont vérifiés dans le catalogue avant '
                          'd’être proposés.'),
            ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.listName,
    required this.onClose,
    required this.wide,
  });

  final String listName;
  final VoidCallback onClose;

  /// La page entière du grand écran : des marges de page.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final side = wide ? 40.0 : 16.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(side, wide ? 22 : 14, side - 8, 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surfaceElevated,
              border: Border.all(color: AppColors.border),
            ),
            child: const Icon(AppIcons.isNew,
                size: 18, color: AppColors.accentMuted),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Assistant de liste'),
                  style: const TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('Ne travaille que sur « {0} »', [listName]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.footnote,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onClose,
            tooltip: tr('Fermer'),
            iconSize: 20,
            icon: const Icon(AppIcons.close),
          ),
        ],
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({
    required this.proposal,
    required this.current,
    required this.onToggle,
    required this.onSelectAll,
    required this.onApply,
    required this.onUndo,
    required this.onRequest,
  });

  final AssistantProposal proposal;
  final bool current;
  final ValueChanged<ListAssistantTitle> onToggle;
  final ValueChanged<bool> onSelectAll;
  final VoidCallback onApply;
  final VoidCallback onUndo;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    final reply = proposal.answer.reply.trim();
    final empty = proposal.answer.titles.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (reply.isNotEmpty || empty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AssistantReplyText(
              reply.isNotEmpty
                  ? reply
                  : tr('Je n’ai trouvé aucun titre à proposer pour cette '
                      'demande.'),
            ),
          ),
        ListAssistantProposalCard(
          proposal: proposal,
          current: current,
          onToggle: onToggle,
          onSelectAll: onSelectAll,
          onApply: onApply,
          onUndo: onUndo,
          onRequest: onRequest,
        ),
      ],
    );
  }
}
