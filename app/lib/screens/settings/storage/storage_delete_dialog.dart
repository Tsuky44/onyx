import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../../../widgets/global/onyx_toast.dart';
import '../widgets/settings_ui.dart' show BannerTone, SettingsBanner;
import 'storage_target.dart';
import 'storage_task_route.dart';
import 'storage_texts.dart';

/// Supprime le titre ou la saison [id] chez le serveur.
typedef StorageDelete = Future<StorageDeleteReport> Function(
  int id, {
  required bool stopTracking,
});

/// Demande confirmation, puis supprime [item], ou sa seule saison [season].
/// Rend ce que le serveur a fait, ou nul si rien n'a été supprimé (annulé,
/// titre en cours de lecture, suppression bloquée, échec). [blocked] : pourquoi
/// le serveur ne pourra pas supprimer ce titre, dit d'avance.
///
/// Le résultat ne passe pas par la fenêtre : elle peut être refermée de force
/// pendant que le serveur efface (déconnexion, lien de lecture), et ce qui a
/// été supprimé doit quand même quitter la liste et se dire.
///
/// Aucune suppression ne part sans passer par ici ou par le volet de la
/// suppression groupée.
Future<StorageDeleteReport?> confirmStorageDelete(
  BuildContext context, {
  required StorageItem item,
  StorageSeason? season,
  required int size,
  required bool trackingChoice,
  required StorageDelete delete,
  String? blocked,
  VoidCallback? onFailed,
}) {
  // Les boutons sont déjà grisés : ceci vaut pour qui arriverait autrement.
  if (blocked != null) {
    showOnyxToast(context, blocked, error: true);
    return Future.value();
  }
  // Une saison n'est protégée que par ses propres épisodes, et la liste ne sait
  // pas laquelle est regardée : c'est le serveur qui le dit.
  if (season == null && item.isPlaying) {
    showOnyxToast(context, storagePlayingText(item), error: true);
    return Future.value();
  }
  final gate = StorageTaskGate();
  // Celui de l'app : il reste quand l'écran est parti.
  final messenger = ScaffoldMessenger.of(context);
  final answer = Completer<StorageDeleteReport?>();
  void settle([StorageDeleteReport? report]) {
    if (!answer.isCompleted) answer.complete(report);
  }

  unawaited(showStorageDialog<void>(
    context,
    gate: gate,
    builder: (_) => StorageDeleteDialog(
      gate: gate,
      item: item,
      season: season,
      size: size,
      trackingChoice: trackingChoice,
      delete: delete,
      onDeleted: settle,
      onFailed: onFailed,
      onFailedUnseen: (error) {
        if (messenger.mounted) {
          showOnyxToastOn(messenger, storageDeleteError(error), error: true);
        }
        settle();
      },
    ),
  ).whenComplete(() {
    // Refermée pendant que le serveur travaille : sa réponse compte encore.
    if (!gate.busy) settle();
  }));
  return answer.future;
}

/// La fenêtre de confirmation, qui montre ensuite l'avancement : elle ne se
/// referme que quand le serveur a répondu.
class StorageDeleteDialog extends StatefulWidget {
  const StorageDeleteDialog({
    super.key,
    required this.gate,
    required this.item,
    required this.season,
    required this.size,
    required this.trackingChoice,
    required this.delete,
    required this.onDeleted,
    required this.onFailedUnseen,
    this.onFailed,
  });

  final StorageTaskGate gate;
  final StorageItem item;
  final StorageSeason? season;
  final int size;
  final bool trackingChoice;
  final StorageDelete delete;

  /// Le serveur a supprimé, que la fenêtre soit encore là ou non.
  final void Function(StorageDeleteReport report) onDeleted;

  /// Il a refusé, et la fenêtre n'est plus là pour le dire.
  final void Function(Object error) onFailedUnseen;
  final VoidCallback? onFailed;

  @override
  State<StorageDeleteDialog> createState() => _StorageDeleteDialogState();
}

class _StorageDeleteDialogState extends State<StorageDeleteDialog> {
  /// Cochée à chaque ouverture : un choix d'hier ne doit pas faire
  /// retélécharger ce qu'on supprime aujourd'hui.
  bool _stopTracking = true;
  bool _deleting = false;
  String? _error;

  Future<void> _run() async {
    // Deux appuis traités avant la reconstruction ne font qu'une suppression.
    if (_deleting) return;
    final season = widget.season;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    setState(() {
      _deleting = true;
      _error = null;
    });
    widget.gate.hold();
    final StorageDeleteReport report;
    try {
      report = await widget.delete(
        season?.id ?? widget.item.id,
        stopTracking: !widget.trackingChoice || _stopTracking,
      );
    } catch (error) {
      widget.gate.release();
      widget.onFailed?.call();
      if (!mounted || !(route?.isActive ?? false)) {
        widget.onFailedUnseen(error);
        return;
      }
      setState(() {
        _deleting = false;
        _error = storageDeleteError(error);
      });
      return;
    }
    // Hors du `try` : une fois le titre supprimé, plus rien ne doit pouvoir se
    // lire comme un échec.
    widget.gate.release();
    widget.onDeleted(report);
    if (mounted) closeStorageRoute(navigator, route);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final season = widget.season;
    final error = _error;
    final name = season == null
        ? item.title
        : tr('la saison {0} de {1}', [season.number, item.title]);
    return OnyxDialog(
      // Après un échec, « Annuler » reprend le focus : il l'a perdu quand les
      // boutons se sont grisés, et la télécommande n'en aurait plus.
      key: ValueKey(_deleting),
      title: tr('Supprimer {0} ?', [name]),
      icon: AppIcons.delete,
      destructive: true,
      message: _deleting
          ? null
          : widget.trackingChoice
              ? tr('Les fichiers ({0}) seront effacés du disque et retirés '
                  'd’Onyx, pour tous les comptes.', [formatBytes(widget.size)])
              : tr('Les fichiers ({0}) seront effacés du disque et retirés '
                  'd’Onyx, pour tous les comptes. MediaHub le retire aussi de sorraa '
                  '(ou de Radarr/Sonarr) et supprime ses demandes. C’est définitif.',
                  [formatBytes(widget.size)]),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _deleting
            ? [
                StorageBusyLine(
                  gate: widget.gate,
                  text: widget.trackingChoice && !_stopTracking
                      ? tr('Suppression des fichiers…')
                      : tr('Suppression des fichiers et arrêt du suivi…'),
                ),
              ]
            : [
                if (error != null)
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: SettingsBanner(error, tone: BannerTone.error),
                  ),
                const StorageIrreversible(),
                if (widget.trackingChoice) ...[
                  const SizedBox(height: 12),
                  StorageTrackingChoice(
                    value: _stopTracking,
                    onChanged: (value) =>
                        setState(() => _stopTracking = value),
                  ),
                ],
              ],
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          autofocus: true,
          onPressed: _deleting ? null : () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
          label: _deleting ? tr('Suppression…') : tr('Supprimer'),
          primary: true,
          onPressed: _deleting ? null : _run,
        ),
      ],
    );
  }
}

/// « Cette action est irréversible et supprimera les fichiers. »
class StorageIrreversible extends StatelessWidget {
  const StorageIrreversible({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(AppIcons.error, size: 16, color: AppColors.error),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            tr('Cette action est irréversible et supprimera les fichiers.'),
            style: const TextStyle(
              color: AppColors.error,
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w500,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

/// La case « Arrêter le suivi (recommandé) » : toute sa surface la coche.
class StorageTrackingChoice extends StatelessWidget {
  const StorageTrackingChoice({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = tr('Arrêter le suivi (recommandé)');
    final hint = tr('Retire aussi la surveillance du gestionnaire (Sorraa, '
        'Radarr ou Sonarr) pour éviter le retéléchargement.');
    return StorageTarget(
      label: label,
      hint: hint,
      button: false,
      checked: value,
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(14),
      builder: (context, state) => AnimatedContainer(
        duration: AppMotion.fade(context, AppMotion.micro),
        curve: AppMotion.curve,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: state.hovered ? AppColors.surfaceHover : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StorageCheckMark(value: value, lit: state.hovered),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hint,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppType.subhead,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Une suppression en cours : une barre sans fin, ce qu'elle fait et, si l'on
/// a voulu fermer, pourquoi la fenêtre reste.
class StorageBusyLine extends StatelessWidget {
  const StorageBusyLine({super.key, required this.gate, required this.text});

  final StorageTaskGate gate;
  final String text;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: gate,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Sous « réduire les animations », la phrase suffit : une barre qui
          // défile sans fin est justement ce qu'on a demandé de ne pas voir.
          if (!AppMotion.reduced(context)) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: const LinearProgressIndicator(
                minHeight: 6,
                color: AppColors.error,
                backgroundColor: AppColors.surfaceHover,
              ),
            ),
            const SizedBox(height: 12),
          ],
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.body,
                height: 1.4,
              ),
            ),
          ),
          if (gate.refusals > 0) ...[
            const SizedBox(height: 8),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                tr('La suppression est en cours : attendez qu’elle se '
                    'termine.'),
                style: const TextStyle(
                  color: AppColors.warning,
                  fontSize: AppType.subhead,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
