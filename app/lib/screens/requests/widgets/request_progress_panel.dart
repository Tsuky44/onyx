import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../l10n/tr.dart';
import '../../../models/media_request.dart';
import '../../../models/request_progress.dart';
import '../../../models/request_transfer.dart';
import '../../../providers/media_requests_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/on_screen.dart';
import '../request_stage.dart';
import '../request_transfer_words.dart';
import 'request_journey_track.dart';

/// Ce qui est en route pour un titre, sous les boutons d'une demande : une
/// carte par release, sur le parcours demandé, téléchargement, import,
/// disponible, avec ce que sorraa en sait (vitesse, sources, fichier en cours
/// de copie, raison d'un blocage).
///
/// Tout vient de MediaHub (qui lit sorraa, Radarr ou Sonarr) : l'écran
/// interroge le serveur d'Onyx toutes les [interval] tant qu'il est ouvert,
/// de plus près pendant un import, et ne dessine rien quand rien n'est en
/// cours. Un compagnon qui ne détaille pas ses releases rend un résumé, posé
/// sur le même parcours.
class RequestProgressPanel extends StatefulWidget {
  const RequestProgressPanel({
    super.key,
    required this.tmdbId,
    required this.mediaType,
    this.interval = const Duration(seconds: 5),
    this.activeInterval = const Duration(seconds: 3),
    this.importInterval = const Duration(seconds: 2),
    this.onChanged,
  });

  final int tmdbId;
  final RequestMediaType mediaType;

  /// Le pas du sondage quand rien n'est en route.
  final Duration interval;

  /// Le pas tant qu'une release est en route : sorraa relit son client toutes
  /// les cinq secondes quand on la regarde.
  final Duration activeInterval;

  /// Le pas du sondage pendant qu'un import tourne : une copie avance en
  /// quelques secondes, c'est aussi le pas de l'interface de sorraa.
  final Duration importInterval;

  /// Ce qui est en route a changé de nature : une release est partie, a
  /// changé d'étape ou est arrivée. La fiche relit alors son état (statut,
  /// bouton « Lire ») sans qu'on la rouvre.
  final VoidCallback? onChanged;

  /// Après la fin du suivi, combien de sondages redemandent encore à la fiche
  /// de se relire : le compagnon met quelques secondes à dire « disponible ».
  static const int settleChecks = 6;

  /// Au-delà, le reste est compté : une saison entière fait vingt releases.
  static const int maxShown = 8;

  /// La largeur d'écran à partir de laquelle les quatre étapes ont leur nom.
  static const double labelsFromScreen = 600;

  @override
  State<RequestProgressPanel> createState() => _RequestProgressPanelState();
}

class _RequestProgressPanelState extends State<RequestProgressPanel>
    with OnScreenState<RequestProgressPanel> {
  RequestProgress? _progress;
  Timer? _timer;
  Duration? _pace;

  /// Une lecture est partie et n'est pas revenue : la suivante attend.
  bool _busy = false;

  /// La première lecture est revenue : les suivantes peuvent dire qu'elles
  /// changent quelque chose.
  bool _loaded = false;

  /// Ce qui était en route à la dernière lecture ([_shapeOf]).
  String _shape = '';

  /// Les sondages qui redemandent encore à la fiche de se relire après la
  /// fin du suivi.
  int _settling = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didChangeOnScreen(bool onScreen) {
    // De retour sur l'écran, on relit tout de suite : attendre un pas de
    // minuterie laissait la carte figée sur ce qu'elle montrait en partant.
    if (onScreen && _loaded) unawaited(_refresh());
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Le pas voulu : de près pendant un import, un peu moins tant qu'une
  /// release est en route, tranquille sinon.
  Duration get _wanted {
    final transfers = _progress?.transfers ?? const <RequestTransfer>[];
    if (transfers.any((transfer) =>
        transfer.step == RequestTransferStep.importing &&
        transfer.state == RequestTransferState.active)) {
      return widget.importInterval;
    }
    if (transfers
        .any((transfer) => transfer.state != RequestTransferState.failed)) {
      return widget.activeInterval;
    }
    return widget.interval;
  }

  /// Règle la minuterie sur le pas voulu, ou l'arrête quand l'écran n'est
  /// plus vu. Ne la relance pas si le pas n'a pas changé.
  void _schedule() {
    final pace = isOnScreen ? _wanted : null;
    if (pace == _pace) return;
    _pace = pace;
    _timer?.cancel();
    _timer = pace == null ? null : Timer.periodic(pace, (_) => _refresh());
  }

  /// Ce qui est en route, sans les chiffres : les releases et leur étape. Tant
  /// qu'il ne change pas, seule la carte bouge ; quand il change, la fiche
  /// entière a peut-être changé d'état.
  static String _shapeOf(RequestProgress? progress) {
    if (progress == null) return '';
    if (progress.transfers.isNotEmpty) {
      return [
        for (final transfer in progress.transfers)
          '${transfer.id}:${transfer.stage}'
      ].join(',');
    }
    return '${progress.download == null ? 0 : 1}:${progress.imports.length}';
  }

  Future<void> _refresh() async {
    if (_busy) return;
    _busy = true;
    RequestProgress? progress;
    try {
      progress = await context
          .read<MediaRequestsProvider>()
          .loadProgress(widget.tmdbId, widget.mediaType);
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    final shape = _shapeOf(progress);
    final changed = _loaded && shape != _shape;
    // Tout vient d'arriver : la fiche se relit maintenant, puis encore
    // quelques fois, le temps que le compagnon la dise disponible.
    if (changed && shape.isEmpty) {
      _settling = RequestProgressPanel.settleChecks;
    } else if (shape.isNotEmpty) {
      _settling = 0;
    }
    final settling = !changed && shape.isEmpty && _settling > 0;
    if (settling) _settling--;
    _shape = shape;
    _loaded = true;
    setState(() => _progress = progress);
    _schedule();
    if (changed || settling) widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    if (progress == null) return const SizedBox.shrink();
    final labels = MediaQuery.sizeOf(context).width >=
        RequestProgressPanel.labelsFromScreen;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 580),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: progress.transfers.isNotEmpty
            ? _transferCards(progress.transfers, labels)
            : _summaryCards(progress, labels),
      ),
    );
  }

  /// Une carte par release, comme MediaHub les range (l'import d'abord).
  List<Widget> _transferCards(List<RequestTransfer> transfers, bool labels) {
    final shown = transfers.take(RequestProgressPanel.maxShown).toList();
    final hidden = transfers.length - shown.length;
    return [
      for (final transfer in shown) _transferCard(transfer, labels),
      if (hidden > 0)
        Padding(
          padding: const EdgeInsets.only(top: 10, left: 4),
          child: Text(
            trPlural(
              hidden,
              '+ {0} autre release en route',
              '+ {0} autres releases en route',
            ),
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: AppType.footnote,
            ),
          ),
        ),
    ];
  }

  Widget _transferCard(RequestTransfer transfer, bool labels) {
    final words = RequestTransferWords.of(transfer);
    return _JourneyCard(
      unit: RequestTransferWords.unit(transfer),
      title: transfer.releaseName,
      label: words.label,
      steps: RequestTimeline.transferSteps(transfer.step, transfer.state),
      progress: transfer.progress / 100,
      details: words.details,
      note: words.note,
      origin: RequestTransferWords.origin(transfer),
      failed: transfer.state == RequestTransferState.failed,
      labels: labels,
    );
  }

  /// Le résumé d'un compagnon qui ne détaille pas ses releases (Radarr,
  /// Sonarr, Seerr, un MediaHub plus ancien) : un téléchargement, des
  /// imports, sur le même parcours.
  List<Widget> _summaryCards(RequestProgress progress, bool labels) {
    final download = progress.download;
    return [
      if (download != null)
        _JourneyCard(
          title: download.releaseTitle,
          label: tr('Téléchargement'),
          steps: RequestTimeline.transferSteps(
              RequestTransferStep.downloading, RequestTransferState.active),
          progress: download.progress / 100,
          details: [
            tr('{0} %', [download.progress.round()]),
            if (download.speed case final speed?) speed,
            if (download.sizeLeft case final left?) tr('reste {0}', [left]),
            if (download.timeLeft case final time?) tr('{0} restant', [time]),
          ],
          labels: labels,
        ),
      for (final item in progress.imports)
        _JourneyCard(
          title: item.releaseName,
          label: item.failed ? tr('Import échoué') : tr('Import en cours'),
          steps: RequestTimeline.transferSteps(
              RequestTransferStep.importing,
              item.failed
                  ? RequestTransferState.failed
                  : RequestTransferState.active),
          progress: item.progress / 100,
          details: [
            tr('{0} %', [item.progress.round()]),
            tr('{0} sur {1} fichiers copiés', [item.filesDone, item.files]),
            tr('{0} sur {1}', [item.sizeDone, item.size]),
          ],
          note: item.failed
              ? item.message
              : switch (item.current) {
                  final current? => tr('Copie de {0}', [current]),
                  null => null,
                },
          failed: item.failed,
          labels: labels,
        ),
    ];
  }
}

/// Une release sur son parcours : son nom, où elle en est, ses quatre points
/// et ses chiffres.
class _JourneyCard extends StatelessWidget {
  const _JourneyCard({
    required this.label,
    required this.steps,
    required this.progress,
    required this.details,
    required this.labels,
    this.unit,
    this.title,
    this.note,
    this.origin,
    this.failed = false,
  });

  /// « S02E05 » ou « Saison 2 » ; null pour un film.
  final String? unit;
  final String? title;

  /// L'étape en quelques mots : « Téléchargement », « Copie », « Bloqué »…
  final String label;
  final List<RequestStep> steps;

  /// De 0 à 1 : l'avancement de l'étape en cours.
  final double progress;
  final List<String> details;

  /// Le fichier en cours de copie, ou la raison d'un blocage ou d'un échec.
  final String? note;

  /// L'indexeur, le client et le protocole.
  final String? origin;
  final bool failed;
  final bool labels;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(
      color: AppColors.textMuted,
      fontSize: AppType.micro,
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (unit case final unitName?) ...[
                Text(
                  unitName,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.footnote,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
              const SizedBox(width: 10),
              // Bornée : « Réservation de l’espace disque » sur un téléphone,
              // ou un texte agrandi, pousserait la ligne hors de la carte.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: failed ? AppColors.error : AppColors.warning,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.footnote,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            container: true,
            label: tr('Étape : {0}', [label]),
            child: ExcludeSemantics(
              child: RequestJourneyTrack(
                steps: steps,
                progress: progress,
                labels: labels,
              ),
            ),
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              details.join(' • '),
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: AppType.footnote,
              ),
            ),
          ],
          if (note case final noteText?) ...[
            const SizedBox(height: 4),
            Text(
              noteText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: failed ? AppColors.error : AppColors.textMuted,
                fontSize: AppType.footnote,
              ),
            ),
          ],
          if (origin case final originText?) ...[
            const SizedBox(height: 4),
            Text(
              originText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ],
        ],
      ),
    );
  }
}
