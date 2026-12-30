import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/assistant/assistant_countdown.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';
import '../saga_assistant.dart';

/// Le bouton de l'assistant sur la page d'une saga, et ce qu'il en advient :
/// l'attente, l'échec, ou rien à ajouter. Rien quand il n'est pas ouvert au
/// compte.
class SagaAssistantBar extends StatelessWidget {
  const SagaAssistantBar({super.key, required this.assistant, this.lead});

  final SagaAssistant assistant;

  /// Le bouton qui précède celui de l'assistant, sur la même ligne. Il reste
  /// quand l'assistant n'est pas ouvert.
  final Widget? lead;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([assistant, assistant.provider]),
      builder: (context, _) {
        if (!assistant.isOpen) return lead ?? const SizedBox.shrink();
        final waiting = assistant.wait.active;
        final note = _note(waiting);
        return Wrap(
          spacing: 14,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (lead != null) lead!,
            OnyxCapsuleButton(
              label: assistant.groups.isEmpty
                  ? tr('Compléter la saga')
                  : tr('Compléter à nouveau'),
              icon: AppIcons.isNew,
              busy: assistant.busy,
              onPressed: waiting ? null : assistant.complete,
            ),
            if (waiting) AssistantCountdownRing(wait: assistant.wait),
            if (note != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    note,
                    style: TextStyle(
                      color: assistant.error != null
                          ? AppColors.warning
                          : AppColors.textMuted,
                      fontSize: AppType.subhead,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  String? _note(bool waiting) {
    if (assistant.busy) {
      return tr('L’assistant cherche ce qui entoure cette saga…');
    }
    if (waiting) return tr('La demande part seule au bout du décompte.');
    if (assistant.error case final error?) return error;
    if (assistant.foundNothing) {
      return tr('L’assistant n’a rien trouvé d’autre dans cet univers.');
    }
    if (assistant.groups.isNotEmpty) return null;
    return tr('L’assistant ajoute les séries, les films dérivés et les '
        'documentaires du même univers.');
  }
}
