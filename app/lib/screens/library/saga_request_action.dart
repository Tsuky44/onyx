import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/watch_list_request.dart';
import '../../theme/app_icons.dart';
import '../../widgets/global/onyx_dialog.dart';
import '../requests/grouped_request.dart';
import 'saga_request.dart';

/// « Tout demander » sur la page d'une saga : les titres ni sur le serveur ni
/// en route partent ensemble, après confirmation.
///
/// [context] est celui de la page, pas du bouton : une fois tout demandé, le
/// bouton s'en va, et le récapitulatif s'ouvre encore.
///
/// [films] à demander dans la saga, [extras] parmi les ajouts de l'assistant.
Future<void> requestSaga(
  BuildContext context, {
  required SagaRequest request,
  required String name,
  required int films,
  required int extras,
}) async {
  final scope = await showOnyxDialog<SagaRequestScope>(
    context: context,
    builder: (dialogContext) {
      void pick(SagaRequestScope? scope) =>
          Navigator.of(dialogContext).pop(scope);
      return OnyxDialog(
        icon: AppIcons.request,
        title: tr('Demander les titres de « {0} »', [name]),
        message: [
          if (films > 0)
            trPlural(films, '{0} film de la saga', '{0} films de la saga'),
          if (extras > 0)
            trPlural(extras, '{0} titre ajouté par l’assistant',
                '{0} titres ajoutés par l’assistant'),
        ].join(' · '),
        actions: [
          OnyxDialogAction(
            label: tr('Annuler'),
            onPressed: () => pick(null),
          ),
          if (films > 0 && extras > 0)
            OnyxDialogAction(
              label: tr('Tout demander'),
              onPressed: () => pick(SagaRequestScope.all),
            ),
          OnyxDialogAction(
            label: films > 0 && extras > 0
                ? tr('Seulement les films')
                : tr('Demander'),
            primary: true,
            autofocus: true,
            onPressed: () => pick(
                films > 0 ? SagaRequestScope.films : SagaRequestScope.all),
          ),
        ],
      );
    },
  );
  if (scope == null || !context.mounted) return;
  await sendGroupedRequest(
    context,
    count: scope == SagaRequestScope.films ? films : films + extras,
    send: () => request.send(scope),
  );
}
