import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/assistant/assistant_chat.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';
import 'recommend_results.dart';
import 'recommend_session.dart';

/// L'assistant de l'onglet Demandes : on lui dit ce qu'on a envie de
/// regarder, il recommande des titres vérifiés dans le catalogue, et l'on
/// ouvre ceux qui tentent (ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).
///
/// Le même panneau se pose à droite du catalogue sur grand écran et en
/// feuille sur téléphone : c'est l'écran des demandes qui choisit. La
/// recherche, elle, pose [RecommendConversation] seule sous sa propre barre.
class RecommendPanel extends StatefulWidget {
  const RecommendPanel({
    super.key,
    required this.session,
    required this.canRequest,
    required this.onOpen,
    required this.onClose,
  });

  final RecommendSession session;

  /// Le compte peut demander un titre que le serveur n'a pas.
  final bool canRequest;

  /// Ouvre un titre recommandé, depuis le contexte de sa rangée.
  final void Function(BuildContext context, ListAssistantTitle title) onOpen;
  final VoidCallback onClose;

  /// Ce qu'il reste au compte aujourd'hui, ou pourquoi il ne peut plus rien
  /// demander : la ligne sous le champ.
  static String quotaLine(RecommendSession session) {
    if (session.spent) {
      return tr('Limite du jour atteinte. Elle se remet à zéro demain.');
    }
    final access = session.access;
    if (!access.available) {
      return tr('Les titres sont vérifiés dans le catalogue avant d’être '
          'proposés.');
    }
    return trPlural(
      access.remaining,
      '{0} demande restante aujourd’hui · les titres sont vérifiés dans le '
          'catalogue.',
      '{0} demandes restantes aujourd’hui · les titres sont vérifiés dans le '
          'catalogue.',
    );
  }

  @override
  State<RecommendPanel> createState() => _RecommendPanelState();
}

class _RecommendPanelState extends State<RecommendPanel> {
  final _input = TextEditingController();

  RecommendSession get _session => widget.session;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final question = _input.text.trim();
    if (question.isEmpty || _session.thinking) return;
    _input.clear();
    _session.ask(question);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(onClose: widget.onClose),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: RecommendConversation(
              session: _session,
              canRequest: widget.canRequest,
              onOpen: widget.onOpen,
            ),
          ),
          AssistantComposer(
            controller: _input,
            enabled: !_session.thinking && !_session.spent,
            onSend: _send,
            hint: tr('Dis ce que tu as envie de regarder'),
            maxLength: RecommendSession.maxQuestionLength,
            note: RecommendPanel.quotaLine(_session),
          ),
        ],
      ),
    );
  }
}

/// La conversation avec l'assistant, sans champ : ses deux réglages, ce
/// qu'il dit avant la première demande, puis les demandes et ses réponses.
///
/// Le champ est à celui qui la pose : le compositeur de [RecommendPanel]
/// dans les Demandes, la barre de recherche elle-même dans la recherche (ADR
/// 2026-12-07-fytroz-la-recherche-a-un-mode-assistant), qui affiche alors
/// [quota] sous la conversation puisqu'elle n'a pas de ligne sous son champ.
class RecommendConversation extends StatefulWidget {
  const RecommendConversation({
    super.key,
    required this.session,
    required this.canRequest,
    required this.onOpen,
    this.quota = false,
    this.bottomInset = 0,
  });

  final RecommendSession session;

  /// Le compte peut demander un titre que le serveur n'a pas.
  final bool canRequest;

  /// Ouvre un titre recommandé, depuis le contexte de sa rangée.
  final void Function(BuildContext context, ListAssistantTitle title) onOpen;

  /// Vrai pour finir la conversation par ce qu'il reste au compte.
  final bool quota;

  /// Ce que le bas de l'écran recouvre (la bulle de recherche du téléphone) :
  /// la dernière réponse s'arrête au-dessus.
  final double bottomInset;

  @override
  State<RecommendConversation> createState() => _RecommendConversationState();
}

class _RecommendConversationState extends State<RecommendConversation> {
  final _scroll = ScrollController();
  int _seenTurns = 0;
  bool _seenThinking = false;

  RecommendSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    _seenTurns = _session.turns.length;
    // Ce qu'il reste au compte a pu changer depuis la dernière ouverture.
    _session.refreshAccess();
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: true));
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _scroll.dispose();
    super.dispose();
  }

  /// Une demande posée ou une réponse arrivée : la conversation descend
  /// jusqu'à elle. Un réglage basculé ne déplace rien.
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final turns = _session.turns;
        final spent = _session.spent;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Options(session: _session),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(16, 16, 16, 12 + widget.bottomInset),
                children: [
                  if (turns.isEmpty)
                    _Welcome(onPick: spent ? null : _session.ask)
                  else
                    for (final turn in turns)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: switch (turn) {
                          RecommendQuestion(:final text) =>
                            AssistantQuestionBubble(text: text),
                          RecommendReply(:final answer) => _Reply(
                              answer: answer,
                              canRequest: widget.canRequest,
                              onOpen: widget.onOpen,
                            ),
                        },
                      ),
                  if (_session.thinking) const AssistantThinking(),
                  if (_session.error != null)
                    AssistantFailure(
                        message: _session.error!, onRetry: _session.retry),
                  if (widget.quota)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        RecommendPanel.quotaLine(_session),
                        style: const TextStyle(
                          fontSize: AppType.caption,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onClose});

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
                  tr('Assistant'),
                  style: const TextStyle(
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('Recommande quoi regarder'),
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

/// Les deux réglages qui accompagnent chaque demande.
class _Options extends StatelessWidget {
  const _Options({required this.session});

  final RecommendSession session;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          _Option(
            label: tr('Sur le serveur uniquement'),
            value: session.serverOnly,
            onChanged: (value) => session.serverOnly = value,
          ),
          _Option(
            label: tr('Tenir compte de ce que j’ai regardé'),
            hint: tr('Les derniers titres que tu as terminés sont joints à la '
                'demande, sans ton nom.'),
            value: session.useHistory,
            onChanged: (value) => session.useHistory = value,
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (hint != null && value) ...[
                      const SizedBox(height: 2),
                      Text(
                        hint!,
                        style: const TextStyle(
                          fontSize: AppType.caption,
                          height: 1.35,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: value,
                onChanged: onChanged,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
        ),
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
      tr('Des films d’après ce que j’ai l’habitude de regarder'),
      tr('Une comédie qui est sur le serveur'),
      tr('Une série courte à finir en un week-end'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Dis ce que tu as envie de regarder : un genre, une humeur, '
              '« comme tel film », ou d’après tes habitudes. Je recommande des '
              'titres, et je dis lesquels sont déjà sur le serveur.'),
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

class _Reply extends StatelessWidget {
  const _Reply({
    required this.answer,
    required this.canRequest,
    required this.onOpen,
  });

  final RecommendationAnswer answer;
  final bool canRequest;
  final void Function(BuildContext context, ListAssistantTitle title) onOpen;

  @override
  Widget build(BuildContext context) {
    final reply = answer.reply.trim();
    // Ce que le modèle dit vaut pour ce qu'il a cité : quand le serveur n'en
    // a rien gardé, c'est cela qu'il faut dire.
    final text = answer.titles.isEmpty &&
            answer.serverOnly &&
            answer.notOnServer > 0
        ? tr('Rien de ce que j’ai trouvé n’est sur le serveur. Demande sans te '
            'limiter au serveur pour voir ces idées.')
        : reply.isNotEmpty
            ? reply
            : answer.titles.isEmpty
                ? tr('Je n’ai trouvé aucun titre à proposer pour cette '
                    'demande.')
                : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: AppType.body,
                height: 1.45,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        RecommendResults(
          answer: answer,
          canRequest: canRequest,
          onOpen: onOpen,
        ),
      ],
    );
  }
}
