import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../screens/player/widgets/onyx/onyx_capsule_button.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../tv/tv_mode.dart';
import 'assistant_countdown.dart';
import 'assistant_wait.dart';

/// Les pièces d'une conversation avec l'assistant, communes à celui des
/// listes et à celui des demandes : la bulle d'une demande, l'attente,
/// l'échec qui se retente et le champ où l'on écrit.

/// La largeur de lecture d'une conversation plein écran : les bulles, les
/// réponses et le champ s'y alignent au centre (ADR
/// 2026-12-08-fytroz-l-assistant-prend-tout-l-ecran). Les affiches, elles,
/// prennent [postersWidth].
abstract final class AssistantLayout {
  static const double readingWidth = 860;
  static const double postersWidth = 1344;

  /// En dessous, la conversation est celle d'un téléphone : pas de fond tiré
  /// de l'affiche, et les affiches défilent en rangée.
  static const double wideFrom = 900;
}

/// Pose [child] au centre, sur au plus [maxWidth].
class AssistantColumn extends StatelessWidget {
  const AssistantColumn({
    super.key,
    required this.child,
    this.maxWidth = AssistantLayout.readingWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Ce que l'assistant répond, précédé de son étoile.
class AssistantReplyText extends StatelessWidget {
  const AssistantReplyText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surfaceElevated,
            border: Border.all(color: AppColors.border),
          ),
          child: const Icon(AppIcons.isNew,
              size: 16, color: AppColors.accentMuted),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: AssistantText(
              text,
              style: const TextStyle(
                fontSize: AppType.callout,
                height: 1.55,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Un texte de la conversation : une demande, une réponse, un échec. Il se
/// sélectionne et se copie, à la souris ou d'un appui long : copier la
/// réponse ou reprendre sa demande pour la retoucher était impossible.
///
/// Sur un téléviseur, un texte simple : un `SelectableText` y prend le focus,
/// et chaque bulle deviendrait un arrêt de plus pour la télécommande, sans
/// rien à copier au bout.
class AssistantText extends StatelessWidget {
  const AssistantText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (TvScope.of(context)) return Text(text, style: style);
    return SelectableText(text, style: style);
  }
}

/// Ce que la conversation montre avant la première demande : une question,
/// ce que l'assistant sait faire et quelques demandes toutes prêtes.
class AssistantWelcome extends StatelessWidget {
  const AssistantWelcome({
    super.key,
    required this.title,
    required this.text,
    required this.ideas,
    required this.onPick,
  });

  final String title;
  final String text;
  final List<String> ideas;

  /// Null quand le compte n'a plus de demande aujourd'hui.
  final ValueChanged<String>? onPick;

  @override
  Widget build(BuildContext context) {
    final pick = onPick;
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surfaceElevated,
              border: Border.all(color: AppColors.border),
            ),
            child: const Icon(AppIcons.isNew,
                size: 24, color: AppColors.accentMuted),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppType.title2,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppType.body,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final idea in ideas)
                OnyxCapsuleButton(
                  label: idea,
                  onPressed: pick == null ? null : () => pick(idea),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ce que le compte a demandé, à droite de la conversation.
class AssistantQuestionBubble extends StatelessWidget {
  const AssistantQuestionBubble({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.24),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: AssistantText(
            text,
            style: const TextStyle(
              fontSize: AppType.callout,
              height: 1.4,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// La réponse est attendue : le service gratuit peut prendre son temps.
class AssistantThinking extends StatelessWidget {
  const AssistantThinking({super.key});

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

/// Une demande restée sans réponse : pourquoi, et de quoi la reposer.
class AssistantFailure extends StatelessWidget {
  const AssistantFailure({
    super.key,
    required this.message,
    required this.onRetry,
  });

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
          AssistantText(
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

/// Le champ où l'on écrit à l'assistant, en pilule au bas de la
/// conversation, son bouton d'envoi qui devient le décompte quand la demande
/// attend son tour, et la ligne qui dit ce qu'il reste au compte.
class AssistantComposer extends StatelessWidget {
  const AssistantComposer({
    super.key,
    required this.controller,
    required this.wait,
    required this.enabled,
    required this.onSend,
    required this.hint,
    required this.maxLength,
    required this.note,
  });

  final TextEditingController controller;

  /// L'attente du service : pendant le décompte, le champ reste modifiable
  /// et c'est son texte qui part.
  final AssistantWait wait;
  final bool enabled;
  final VoidCallback onSend;
  final String hint;

  /// Ce que le serveur accepte d'une demande, en caractères.
  final int maxLength;

  /// La ligne sous le champ : ce qu'il reste au compte, ou pourquoi il ne
  /// peut plus rien demander.
  final String note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 10, 16, 14 + MediaQuery.paddingOf(context).bottom),
      child: AssistantColumn(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListenableBuilder(
              listenable: wait,
              builder: (context, _) => _pill(context),
            ),
            const SizedBox(height: 8),
            Text(
              note,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppType.caption,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(BuildContext context) {
    // Pendant le décompte, le champ reste ouvert : la demande s'y retouche
    // jusqu'à son départ.
    final writable = enabled || wait.active;
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 40,
            offset: Offset(0, 16),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(AppIcons.isNew, size: 18, color: AppColors.accentMuted),
          const SizedBox(width: 12),
          Expanded(
            child: TvDeferredKeyboard(
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              builder: (context, focusNode, canRequestFocus) => TextField(
                controller: controller,
                focusNode: focusNode,
                canRequestFocus: canRequestFocus,
                // En lecture seule plutôt que désactivé pendant l'attente :
                // un champ désactivé ne laisse ni sélectionner ni copier.
                readOnly: !writable,
                minLines: 1,
                maxLines: 4,
                maxLength: maxLength,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  if (enabled && !wait.active) onSend();
                },
                style: const TextStyle(
                  fontSize: AppType.callout,
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  counterText: '',
                  hintText: hint,
                  hintStyle: const TextStyle(
                    fontSize: AppType.callout,
                    color: AppColors.textMuted,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          AssistantSendButton(
            wait: wait,
            enabled: enabled,
            onSend: onSend,
          ),
        ],
      ),
    );
  }
}
