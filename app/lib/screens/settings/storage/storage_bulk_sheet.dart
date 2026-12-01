import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../widgets/global/onyx_toast.dart';
import 'storage_bulk_delete.dart';
import 'storage_bulk_row.dart';
import 'storage_delete_dialog.dart';
import 'storage_target.dart';
import 'storage_task_route.dart';
import 'storage_texts.dart';
import 'storage_toolbar.dart' show storageDangerStyle;

/// Supprime le titre [item], avec ou sans arrêt du suivi.
typedef StorageBulkAction = Future<StorageDeleteReport> Function(
  StorageItem item, {
  required bool stopTracking,
});

/// Ouvre le volet de la suppression groupée. La liste [targets] est figée ici :
/// elle ne bouge plus quand les lignes supprimées quittent la page. Rend la
/// main à la fermeture du volet.
Future<void> showStorageBulkDelete(
  BuildContext context, {
  required List<StorageItem> targets,
  required bool trackingChoice,
  required StorageBulkAction delete,
  required void Function(StorageItem item) onDeleted,
  required VoidCallback onFinished,
}) {
  final gate = StorageTaskGate();
  // Celui de l'app, et non celui de la page : si l'écran est refermé de force
  // pendant la suppression, il reste pour dire où elle s'est arrêtée.
  final messenger = ScaffoldMessenger.of(context);
  return showStorageSheet<void>(
    context,
    gate: gate,
    builder: (_, background) => StorageBulkSheet(
      gate: gate,
      background: background,
      targets: targets,
      trackingChoice: trackingChoice,
      delete: delete,
      onDeleted: onDeleted,
      onFinished: onFinished,
      messenger: messenger,
    ),
  );
}

/// Le volet de la suppression groupée : la confirmation, puis l'avancement en
/// direct, puis le résultat. Un seul volet pour les trois, au lieu des deux
/// petites fenêtres de MediaHub : la liste garde sa place d'un bout à l'autre.
class StorageBulkSheet extends StatefulWidget {
  const StorageBulkSheet({
    super.key,
    required this.gate,
    required this.background,
    required this.targets,
    required this.trackingChoice,
    required this.delete,
    required this.onDeleted,
    required this.onFinished,
    required this.messenger,
  });

  final StorageTaskGate gate;

  /// Le fond où le volet se pose : l'avancement, épinglé, cache les lignes
  /// qui passent dessous.
  final Color background;
  final List<StorageItem> targets;
  final bool trackingChoice;
  final StorageBulkAction delete;
  final void Function(StorageItem item) onDeleted;
  final VoidCallback onFinished;
  final ScaffoldMessengerState messenger;

  @override
  State<StorageBulkSheet> createState() => _StorageBulkSheetState();
}

class _StorageBulkSheetState extends State<StorageBulkSheet> {
  bool _stopTracking = true;
  final ScrollController _scroll = ScrollController();

  late final StorageBulkDelete _bulk = StorageBulkDelete(
    targets: widget.targets,
    delete: (item) => widget.delete(
      item,
      stopTracking: !widget.trackingChoice || _stopTracking,
    ),
    describeError: storageDeleteError,
    describePlaying: storagePlayingText,
    stopsOn: storageDeleteUncertain,
    onDeleted: widget.onDeleted,
  );

  @override
  void dispose() {
    // Le volet part de force pendant la suppression (déconnexion, serveur
    // changé) : elle s'arrête après le titre en cours, et un message le dit.
    // Se taire ferait croire que tout est supprimé.
    if (_bulk.running) {
      _bulk.abandon();
    } else {
      _bulk.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    // Deux appuis traités avant la reconstruction : le second relâcherait la
    // garde et annoncerait la fin pendant que le premier supprime.
    if (_bulk.started) return;
    widget.gate.hold();
    try {
      await _bulk.run();
    } finally {
      widget.gate.release();
      widget.onFinished();
    }
    if (mounted) {
      // La liste a suivi le titre en cours : le résultat, lui, est en haut.
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    final messenger = widget.messenger;
    if (!messenger.mounted) return;
    final complete = _bulk.succeeded == _bulk.total;
    showOnyxToastOn(
      messenger,
      complete
          ? trPlural(_bulk.succeeded, '{0} média supprimé',
              '{0} médias supprimés')
          : tr('Suppression interrompue : {0} sur {1} supprimés.',
              [_bulk.succeeded, _bulk.total]),
      error: !complete,
      duration: const Duration(seconds: 6),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_bulk, widget.gate]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(child: _header()),
                if (_bulk.started) PinnedHeaderSliver(child: _progress()),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  sliver: _rows(),
                ),
              ],
            ),
          ),
          _footer(context),
        ],
      ),
    );
  }

  // La tête

  Widget _header() {
    final bulk = _bulk;
    final title = !bulk.started
        ? trPlural(bulk.total, 'Supprimer {0} média', 'Supprimer {0} médias')
        : !bulk.finished
            ? tr('Suppression en cours…')
            : bulk.skipped > 0
                ? tr('Suppression interrompue')
                : tr('Suppression terminée');
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            liveRegion: bulk.started,
            child: Text(
              title,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: AppType.title2,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                height: 1.25,
              ),
            ),
          ),
          if (!bulk.started) ..._confirmation(),
          if (bulk.finished) ..._outcome(),
        ],
      ),
    );
  }

  List<Widget> _confirmation() {
    final bulk = _bulk;
    final shows = bulk.targets.where((item) => item.isShow).length;
    final movies = bulk.total - shows;
    final what = [
      if (movies > 0) trPlural(movies, '{0} film', '{0} films'),
      if (shows > 0)
        trPlural(shows, '{0} série complète', '{0} séries complètes'),
    ].join(', ');
    return [
      const SizedBox(height: 10),
      Text(
        tr('Vous êtes sur le point de supprimer {0}, soit {1}.',
            [what, formatBytes(bulk.totalBytes)]),
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: AppType.body,
          height: 1.5,
        ),
      ),
      if (bulk.playingCount > 0) ...[
        const SizedBox(height: 10),
        Text(
          trPlural(
            bulk.playingCount,
            '{0} média en cours de lecture ne peut pas être supprimé.',
            '{0} médias en cours de lecture ne peuvent pas être supprimés.',
          ),
          style: const TextStyle(
            color: AppColors.warning,
            fontSize: AppType.subhead,
            height: 1.4,
          ),
        ),
      ],
      const SizedBox(height: 14),
      const StorageIrreversible(),
      if (widget.trackingChoice) ...[
        const SizedBox(height: 14),
        StorageTrackingChoice(
          value: _stopTracking,
          onChanged: (value) => setState(() => _stopTracking = value),
        ),
      ],
      const SizedBox(height: 8),
    ];
  }

  List<Widget> _outcome() {
    final bulk = _bulk;
    final parts = [
      trPlural(bulk.succeeded, '{0} média supprimé', '{0} médias supprimés'),
      if (bulk.failed > 0) tr('{0} en échec', [bulk.failed]),
      if (bulk.skipped > 0)
        trPlural(bulk.skipped, '{0} non traité', '{0} non traités'),
      if (bulk.requestsRemoved > 0)
        tr('{0} demande(s) supprimée(s)', [bulk.requestsRemoved]),
    ];
    return [
      const SizedBox(height: 8),
      Text(
        parts.join(' · '),
        style: TextStyle(
          color:
              bulk.failed > 0 ? AppColors.warning : AppColors.textSecondary,
          fontSize: AppType.body,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 16),
      StorageReadable(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.success.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Espace récupéré'),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                formatBytes(bulk.freedBytes),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.display,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
    ];
  }

  // L'avancement

  Widget _progress() {
    final bulk = _bulk;
    if (bulk.finished) return const SizedBox(width: double.infinity);
    final current = bulk.current;
    final doing = bulk.stopRequested
        ? tr('Arrêt après le média en cours…')
        : current == null
            ? tr('Finalisation…')
            : tr('Suppression de {0}', [current.title]);
    return ColoredBox(
      color: widget.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
        child: StorageBulkProgress(
          processed: bulk.processed,
          total: bulk.total,
          freedBytes: bulk.freedBytes,
          doing: doing,
          refused: widget.gate.refusals > 0,
        ),
      ),
    );
  }

  // La liste

  Widget _rows() {
    final bulk = _bulk;
    final items = bulk.finished ? bulk.byOutcome : bulk.targets;
    return SliverList.builder(
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return StorageBulkRow(
          key: ValueKey(item.id),
          item: item,
          status: bulk.started ? bulk.statusOf(item) : null,
          reason: bulk.reasonOf(item),
          readable: !bulk.running,
        );
      },
    );
  }

  // Le pied

  Widget _footer(BuildContext context) {
    final bulk = _bulk;
    final List<Widget> buttons;
    if (!bulk.started) {
      buttons = [
        OutlinedButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Annuler')),
        ),
        FilledButton.icon(
          style: storageDangerStyle(),
          onPressed: () => unawaited(_run()),
          icon: const Icon(AppIcons.delete, size: 18),
          label: Text(tr('Supprimer ({0})', [bulk.total])),
        ),
      ];
    } else if (!bulk.finished) {
      buttons = [
        Tooltip(
          message: tr('Termine le média en cours puis s’arrête'),
          child: OutlinedButton.icon(
            autofocus: true,
            onPressed: bulk.stopRequested ? null : bulk.stop,
            icon: const Icon(AppIcons.stop, size: 16),
            label: Text(tr('Interrompre')),
          ),
        ),
      ];
    } else {
      buttons = [
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('OK')),
        ),
      ];
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.glassBorder)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
        // Deux boutons côte à côte, ou l'un sous l'autre quand le texte est
        // agrandi ou l'écran étroit.
        child: OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 12,
          overflowSpacing: 8,
          children: buttons,
        ),
      ),
    );
  }
}
