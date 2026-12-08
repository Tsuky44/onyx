import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/assistant/assistant_chat.dart';
import '../../../widgets/global/assistant/assistant_countdown.dart';
import '../../../widgets/global/glass_chrome.dart';
import 'recommend_results.dart';
import 'recommend_session.dart';

/// La conversation avec l'assistant, sans champ : ses deux réglages, ce
/// qu'il dit avant la première demande, puis les demandes et ses réponses.
///
/// Elle prend tout l'écran (ADR 2026-12-08-fytroz-l-assistant-prend-tout-l-ecran) :
/// sur grand écran, une colonne de lecture au centre, les recommandations en
/// grandes affiches et, derrière, le fond tiré de la première. Sur
/// téléphone, les affiches défilent en rangée.
///
/// Le champ est à celui qui la pose : la barre de recherche elle-même (ADR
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

  /// Ouvre un titre recommandé, depuis le contexte de son affiche.
  final void Function(BuildContext context, ListAssistantTitle title) onOpen;

  /// Vrai pour finir la conversation par ce qu'il reste au compte.
  final bool quota;

  /// Ce que le bas de l'écran recouvre (la bulle de recherche du téléphone) :
  /// la dernière réponse s'arrête au-dessus.
  final double bottomInset;

  /// Ce qu'il reste au compte aujourd'hui, ou pourquoi il ne peut plus rien
  /// demander : la ligne qui finit la conversation ([quota]).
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
  State<RecommendConversation> createState() => _RecommendConversationState();
}

class _RecommendConversationState extends State<RecommendConversation> {
  final _scroll = ScrollController();
  int _seenTurns = 0;
  bool _seenThinking = false;
  bool _seenWaiting = false;

  RecommendSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    _session.wait.addListener(_onSession);
    _seenTurns = _session.turns.length;
    _seenWaiting = _session.wait.active;
    // Ce qu'il reste au compte a pu changer depuis la dernière ouverture.
    _session.refreshAccess();
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: true));
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _session.wait.removeListener(_onSession);
    _scroll.dispose();
    super.dispose();
  }

  /// Une demande posée, mise en attente ou une réponse arrivée : la
  /// conversation descend jusqu'à elle. Un réglage basculé ne déplace rien.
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

  /// L'affiche de la première recommandation de la dernière réponse : le
  /// fond de la salle.
  String? _backdrop() {
    for (final turn in _session.turns.reversed) {
      if (turn is! RecommendReply) continue;
      for (final title in turn.answer.titles) {
        if (title.posterPath != null) return title.largePosterUrl;
      }
      return null;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) =>
            _body(context, constraints.maxWidth >= AssistantLayout.wideFrom),
      ),
    );
  }

  Widget _turn(RecommendTurn turn) => switch (turn) {
        RecommendQuestion(:final text) => AssistantColumn(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: AssistantQuestionBubble(text: text),
            ),
          ),
        RecommendReply(:final answer) => Padding(
            padding: const EdgeInsets.only(bottom: 32),
            child: _Reply(
              answer: answer,
              canRequest: widget.canRequest,
              onOpen: widget.onOpen,
            ),
          ),
      };

  Widget _body(BuildContext context, bool wide) {
    final turns = _session.turns;
    final spent = _session.spent;
    final side = wide ? 48.0 : 16.0;
    final backdrop = wide && glassBlurs(context) ? _backdrop() : null;
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 560,
          child: AnimatedSwitcher(
            duration: AppMotion.fade(context, AppMotion.reveal),
            child: backdrop == null
                ? const SizedBox.shrink()
                : _Backdrop(key: ValueKey(backdrop), url: backdrop),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 14, side, 4),
              child: _Options(session: _session, centered: wide),
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                    side, 16, side, 16 + widget.bottomInset),
                children: [
                  if (turns.isEmpty)
                    AssistantColumn(
                      child: AssistantWelcome(
                        title: tr('Que veux-tu regarder ?'),
                        text: tr('Dis ce que tu as envie de regarder : un '
                            'genre, une humeur, « comme tel film », ou d’après '
                            'tes habitudes. Je recommande des titres, et je '
                            'dis lesquels sont déjà sur le serveur.'),
                        ideas: [
                          tr('Des films d’après ce que j’ai l’habitude de '
                              'regarder'),
                          tr('Une comédie qui est sur le serveur'),
                          tr('Une série courte à finir en un week-end'),
                        ],
                        onPick: spent ? null : _session.ask,
                      ),
                    )
                  else
                    for (final turn in turns) _turn(turn),
                  if (_session.thinking)
                    const AssistantColumn(child: AssistantThinking()),
                  AssistantColumn(child: AssistantWaiting(wait: _session.wait)),
                  if (_session.error != null)
                    AssistantColumn(
                      child: AssistantFailure(
                          message: _session.error!, onRetry: _session.retry),
                    ),
                  if (widget.quota)
                    AssistantColumn(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          RecommendConversation.quotaLine(_session),
                          textAlign:
                              wide ? TextAlign.center : TextAlign.start,
                          style: const TextStyle(
                            fontSize: AppType.caption,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Derrière la conversation du grand écran, l'affiche de la première
/// recommandation, floutée et fondue dans le noir : la salle s'éteint sur
/// ce qu'on va regarder. Absente là où le verre ne floute pas ([glassBlurs] :
/// mode léger et web).
class _Backdrop extends StatelessWidget {
  const _Backdrop({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: 0.4,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
                  child: AppNetworkImage(
                    url: url,
                    fit: BoxFit.cover,
                    // Floutée, une petite image suffit.
                    decodeWidth: 160,
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x330A0A0A), AppColors.background],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les deux réglages qui accompagnent chaque demande, en pastilles.
class _Options extends StatelessWidget {
  const _Options({required this.session, required this.centered});

  final RecommendSession session;

  /// Au centre sur grand écran, à gauche sur téléphone.
  final bool centered;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          spacing: 8,
          runSpacing: 8,
          children: [
            _OptionPill(
              label: tr('Sur le serveur uniquement'),
              value: session.serverOnly,
              onChanged: (value) => session.serverOnly = value,
            ),
            _OptionPill(
              label: tr('Tenir compte de ce que j’ai regardé'),
              value: session.useHistory,
              onChanged: (value) => session.useHistory = value,
            ),
          ],
        ),
        if (session.useHistory)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('Les derniers titres que tu as terminés sont joints à la '
                  'demande, sans ton nom.'),
              textAlign: centered ? TextAlign.center : TextAlign.start,
              style: const TextStyle(
                fontSize: AppType.caption,
                height: 1.35,
                color: AppColors.textMuted,
              ),
            ),
          ),
      ],
    );
  }
}

class _OptionPill extends StatelessWidget {
  const _OptionPill({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder(
      side: BorderSide(color: value ? AppColors.primary : AppColors.border),
    );
    return Semantics(
      button: true,
      toggled: value,
      child: Material(
        color: value
            ? AppColors.primary.withValues(alpha: 0.16)
            : Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(!value),
          customBorder: shape,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: AppMotion.move(context),
                    width: value ? 7 : 0,
                    height: 7,
                    margin: EdgeInsets.only(right: value ? 8 : 0),
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  // Sur un téléphone étroit ou en grands caractères, le
                  // libellé passe à la ligne au lieu de sortir de la pastille.
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: AppType.subhead,
                        color: value
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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

  /// Ce que le modèle dit vaut pour ce qu'il a cité : quand le serveur n'en
  /// a rien gardé, c'est la raison qu'il faut dire.
  String _text() {
    if (answer.titles.isEmpty) {
      if (answer.serverOnly && answer.notOnServer > 0) {
        return tr('Rien de ce que j’ai trouvé n’est sur le serveur. Demande '
            'sans te limiter au serveur pour voir ces idées.');
      }
      if (answer.alreadySeen > 0) {
        return tr('Tu as déjà vu tout ce que j’ai trouvé. Redemande en '
            'précisant ce que tu cherches pour d’autres idées.');
      }
    }
    final reply = answer.reply.trim();
    if (reply.isNotEmpty) return reply;
    return answer.titles.isEmpty
        ? tr('Je n’ai trouvé aucun titre à proposer pour cette demande.')
        : '';
  }

  @override
  Widget build(BuildContext context) {
    final text = _text();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (text.isNotEmpty)
          AssistantColumn(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: AssistantReplyText(text),
            ),
          ),
        AssistantColumn(
          maxWidth: AssistantLayout.postersWidth,
          child: RecommendResults(
            answer: answer,
            canRequest: canRequest,
            onOpen: onOpen,
          ),
        ),
      ],
    );
  }
}
