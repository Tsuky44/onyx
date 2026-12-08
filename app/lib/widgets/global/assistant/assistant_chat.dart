import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../screens/player/widgets/onyx/onyx_capsule_button.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../tv/tv_mode.dart';

/// Les pièces d'une conversation avec l'assistant, communes à celui des
/// listes et à celui des demandes : la bulle d'une demande, l'attente,
/// l'échec qui se retente et le champ où l'on écrit.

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

/// Ce que le compte a demandé, à droite de la conversation.
class AssistantQuestionBubble extends StatelessWidget {
  const AssistantQuestionBubble({super.key, required this.text});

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
          child: AssistantText(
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

/// Le champ où l'on écrit à l'assistant, son bouton d'envoi et la ligne qui
/// dit ce qu'il reste au compte.
class AssistantComposer extends StatelessWidget {
  const AssistantComposer({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onSend,
    required this.hint,
    required this.maxLength,
    required this.note,
  });

  final TextEditingController controller;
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
                    // En lecture seule plutôt que désactivé pendant l'attente :
                    // un champ désactivé ne laisse ni sélectionner ni copier.
                    readOnly: !enabled,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: maxLength,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) {
                      if (enabled) onSend();
                    },
                    style: const TextStyle(fontSize: AppType.body),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surface,
                      counterText: '',
                      hintText: hint,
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
