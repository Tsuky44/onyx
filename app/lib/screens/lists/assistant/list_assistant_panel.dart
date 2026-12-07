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
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../widgets/global/onyx_toast.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';
import '../../requests/request_availability.dart';
import 'list_assistant_proposal.dart';
import 'list_assistant_session.dart';

/// L'assistant d'une liste : on lui décrit ce qu'on veut y mettre, il propose
/// des titres vérifiés dans le catalogue, et l'on ajoute ceux qu'on garde
/// (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste).
///
/// Il ne travaille que sur cette liste et n'y écrit rien de lui-même. Le même
/// panneau se pose à droite de la liste sur grand écran et en feuille sur
/// téléphone : c'est [ListAssistantHost] qui choisit.
class ListAssistantPanel extends StatefulWidget {
  const ListAssistantPanel({
    super.key,
    required this.session,
    required this.listName,
    required this.onClose,
  });

  final ListAssistantSession session;
  final String listName;
  final VoidCallback onClose;

  @override
  State<ListAssistantPanel> createState() => _ListAssistantPanelState();
}

class _ListAssistantPanelState extends State<ListAssistantPanel> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _seenTurns = 0;
  bool _seenThinking = false;

  ListAssistantSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    _seenTurns = _session.turns.length;
    // Ce qu'il reste au compte a pu changer depuis l'ouverture de la liste.
    context.read<WatchListsProvider>().refreshAssistant();
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: true));
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Une demande posée ou une réponse arrivée : la conversation descend
  /// jusqu'à elle. Une case cochée ne déplace rien.
  void _onSession() {
    final turns = _session.turns.length;
    final thinking = _session.thinking;
    if (turns == _seenTurns && thinking == _seenThinking) return;
    _seenTurns = turns;
    _seenThinking = thinking;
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
    if (question.isEmpty || _session.thinking) return;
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
            _Header(listName: widget.listName, onClose: widget.onClose),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                children: [
                  if (turns.isEmpty)
                    _Welcome(onPick: spent ? null : _send)
                  else
                    for (final turn in turns)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: switch (turn) {
                          AssistantQuestion(:final text) =>
                            _QuestionBubble(text: text),
                          AssistantProposal() => _Answer(
                              proposal: turn,
                              current: _session.isCurrent(turn),
                              onToggle: (title) => _session.toggle(turn, title),
                              onSelectAll: (selected) =>
                                  _session.selectAll(turn, selected: selected),
                              onApply: () => _apply(turn),
                              onUndo: () => _undo(turn),
                              onRequest:
                                  canRequest ? () => _request(turn) : null,
                            ),
                        },
                      ),
                  if (_session.thinking) const _Thinking(),
                  if (_session.error != null)
                    _Failure(message: _session.error!, onRetry: _session.retry),
                ],
              ),
            ),
            _Composer(
              controller: _input,
              enabled: !_session.thinking && !spent,
              onSend: _send,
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
  const _Header({required this.listName, required this.onClose});

  final String listName;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
      child: Row(
        children: [
          const Icon(AppIcons.isNew, size: 20, color: AppColors.accentMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Assistant de liste'),
                  style: const TextStyle(
                    fontSize: AppType.callout,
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
            iconSize: 18,
            icon: const Icon(AppIcons.close),
          ),
        ],
      ),
    );
  }
}

/// Ce que le panneau dit avant la première demande : ce que l'assistant fait,
/// et quelques demandes toutes prêtes.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPick});

  /// Null quand le compte n'a plus de demande aujourd'hui.
  final ValueChanged<String>? onPick;

  @override
  Widget build(BuildContext context) {
    final ideas = [
      tr('Tous les films Marvel dans l’ordre de sortie'),
      tr('Les films du Studio Ghibli, par année'),
      tr('Dix séries de science-fiction à ne pas manquer'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Décris la liste que tu veux : une saga dans l’ordre, un '
              'réalisateur, un thème. Je propose les titres, rangés par '
              'catégorie, et tu gardes ceux que tu veux.'),
          style: const TextStyle(
            fontSize: AppType.body,
            height: 1.45,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final idea in ideas)
              OnyxCapsuleButton(
                label: idea,
                onPressed: onPick == null ? null : () => onPick!(idea),
              ),
          ],
        ),
      ],
    );
  }
}

class _QuestionBubble extends StatelessWidget {
  const _QuestionBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            text,
            style: const TextStyle(
              fontSize: AppType.body,
              height: 1.4,
              color: AppColors.textPrimary,
            ),
          ),
        ),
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
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              reply.isNotEmpty
                  ? reply
                  : tr('Je n’ai trouvé aucun titre à proposer pour cette '
                      'demande.'),
              style: const TextStyle(
                fontSize: AppType.body,
                height: 1.45,
                color: AppColors.textPrimary,
              ),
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

class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr('L’assistant cherche et vérifie les titres…'),
              style: const TextStyle(
                fontSize: AppType.subhead,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: const TextStyle(
              fontSize: AppType.subhead,
              height: 1.4,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          OnyxCapsuleButton(
            label: tr('Réessayer'),
            icon: AppIcons.refresh,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.enabled,
    required this.onSend,
    required this.note,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;

  /// La ligne sous le champ : ce qu'il reste au compte, ou pourquoi il ne
  /// peut plus rien demander.
  final String note;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: const BorderSide(color: AppColors.border),
    );
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TvDeferredKeyboard(
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                  builder: (context, focusNode, canRequestFocus) => TextField(
                    controller: controller,
                    focusNode: focusNode,
                    canRequestFocus: canRequestFocus,
                    enabled: enabled,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: ListAssistantSession.maxQuestionLength,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    style: const TextStyle(fontSize: AppType.body),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surface,
                      counterText: '',
                      hintText: tr('Décris ce que tu veux dans cette liste'),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      border: border,
                      enabledBorder: border,
                      disabledBorder: border,
                      focusedBorder: border.copyWith(
                        borderSide: const BorderSide(
                            color: AppColors.primary, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: enabled ? onSend : null,
                tooltip: tr('Envoyer'),
                iconSize: 18,
                icon: const Icon(AppIcons.moveUp),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            note,
            style: const TextStyle(
              fontSize: AppType.caption,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
