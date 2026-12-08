import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/watch_list.dart';
import '../../models/watch_list_request.dart';
import '../../services/api_client.dart';
import '../../services/notices/notices.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../widgets/global/onyx_dialog.dart';
import 'list_section_actions.dart' show listErrorText;

/// « Demander les titres… » d'une liste (ADR
/// 2026-12-08-fytroz-demander-une-liste-d-un-coup) : le compte choisit tout
/// demander ou seulement ce que le serveur n'a pas, le serveur envoie et trie,
/// puis un récapitulatif dit ce qui est parti, ce qui était déjà là ou déjà
/// demandé, et ce qui a échoué, titre par titre.
///
/// Le menu ne propose la ligne qu'à un compte qui peut demander
/// (`canRequestMedia`) ; le serveur et le compagnon tranchent encore.
Future<void> requestListTitles(
  BuildContext context, {
  required WatchList list,
  required List<WatchListItem> items,
}) async {
  final missing = items.where((i) => !i.isOnServer).length;
  final scope = await _askScope(context, list, items.length, missing);
  if (scope == null || !context.mounted) return;
  final api = context.read<ApiClient>();
  final sending =
      scope == WatchListRequestScope.missing ? missing : items.length;
  // Une longue liste prend du temps : le compte sait que c'est parti, et peut
  // quitter l'écran, le récapitulatif ira alors dans la cloche.
  final waiting = Notices.confirm(
    trPlural(sending, 'Demande de {0} titre en cours…',
        'Demande de {0} titres en cours…'),
    tone: NoticeTone.info,
    duration: const Duration(minutes: 5),
  );
  WatchListRequestResult result;
  try {
    result = await api.requestWatchList(list.id, scope);
  } catch (e) {
    Notices.dismiss(waiting);
    debugPrint('requestListTitles: $e');
    Notices.confirm(
      listErrorText(e, tr('Les demandes n’ont pas pu partir. Réessayez.')),
      error: true,
    );
    return;
  }
  Notices.dismiss(waiting);
  if (!context.mounted) {
    Notices.announce(listRequestSummary(result),
        tone: result.failed > 0 ? NoticeTone.error : NoticeTone.success);
    return;
  }
  await showOnyxDialog<void>(
    context: context,
    builder: (dialogContext) => _RecapDialog(
      result: result,
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );
}

/// Le récapitulatif en une ligne : seules les issues qui ont eu lieu.
String listRequestSummary(WatchListRequestResult result) {
  final parts = [
    if (result.requested > 0)
      trPlural(result.requested, '{0} demandé', '{0} demandés'),
    if (result.available > 0)
      trPlural(result.available, '{0} déjà disponible',
          '{0} déjà disponibles'),
    if (result.alreadyRequested > 0)
      trPlural(result.alreadyRequested, '{0} déjà demandé',
          '{0} déjà demandés'),
    if (result.failed > 0) trPlural(result.failed, '{0} échec', '{0} échecs'),
  ];
  return parts.isEmpty ? tr('Aucun titre à demander') : parts.join(' · ');
}

Future<WatchListRequestScope?> _askScope(
    BuildContext context, WatchList list, int total, int missing) {
  return showOnyxDialog<WatchListRequestScope>(
    context: context,
    builder: (dialogContext) {
      void pick(WatchListRequestScope scope) =>
          Navigator.of(dialogContext).pop(scope);
      return OnyxDialog(
        icon: AppIcons.request,
        title: tr('Demander les titres de « {0} »', [list.displayName]),
        message: missing == 0
            ? trPlural(total, '{0} titre, déjà sur le serveur.',
                '{0} titres, tous déjà sur le serveur.')
            : [
                trPlural(total, '{0} titre', '{0} titres'),
                trPlural(missing, '{0} absent du serveur',
                    '{0} absents du serveur'),
              ].join(' · '),
        actions: [
          OnyxDialogAction(
            label: tr('Annuler'),
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          OnyxDialogAction(
            label: tr('Tout demander'),
            onPressed: () => pick(WatchListRequestScope.all),
          ),
          OnyxDialogAction(
            label: tr('Seulement les non disponibles'),
            primary: true,
            autofocus: true,
            onPressed: missing == 0
                ? null
                : () => pick(WatchListRequestScope.missing),
          ),
        ],
      );
    },
  );
}

/// Les échecs se listent avec leur raison, les huit premiers : au-delà, le
/// compte sait déjà qu'il faut regarder du côté du compagnon.
const _shownFailures = 8;

class _RecapDialog extends StatelessWidget {
  const _RecapDialog({required this.result, required this.onClose});

  final WatchListRequestResult result;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final failures = result.failures.toList();
    return OnyxDialog(
      icon: result.failed > 0 ? AppIcons.info : AppIcons.request,
      title: result.requested > 0
          ? tr('Demandes envoyées')
          : tr('Aucune demande envoyée'),
      message: listRequestSummary(result),
      content: failures.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                for (final f in failures.take(_shownFailures))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: f.title,
                          style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600),
                        ),
                        if (f.error != null && f.error!.isNotEmpty)
                          TextSpan(text: ' · ${f.error}'),
                      ]),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.body,
                      ),
                    ),
                  ),
                if (failures.length > _shownFailures)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      trPlural(failures.length - _shownFailures,
                          'et {0} autre', 'et {0} autres'),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.body,
                      ),
                    ),
                  ),
              ],
            ),
      actions: [
        OnyxDialogAction(
          label: tr('OK'),
          primary: true,
          autofocus: true,
          onPressed: onClose,
        ),
      ],
    );
  }
}
