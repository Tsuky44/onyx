import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../l10n/tr.dart';
import '../../../models/media_request.dart';
import '../../../models/request_progress.dart';
import '../../../models/request_transfer.dart';
import '../../../providers/media_requests_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/on_screen.dart';
import '../request_stage.dart';
import '../request_transfer_words.dart';
import 'request_journey_track.dart';
import 'request_waiting_note.dart';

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
    this.available = false,
    this.waitingMessage,
    this.onChanged,
  });

  final int tmdbId;
  final RequestMediaType mediaType;

  /// Pourquoi rien ne se télécharge encore, tel que le compagnon le dit. Sans
  /// rien en route, le panneau l'écrit sous un parcours arrêté entre
  /// « Demandé » et « Téléchargement », le même que dans « Mes demandes ».
  final String? waitingMessage;

  /// La bibliothèque d'Onyx détient le titre : il est lisible. Onyx ne le dit
  /// qu'une fois le fichier indexé, quelques secondes après l'import ; d'ici
  /// là, la dernière étape d'une release arrivée est encore en cours.
  final bool available;

  /// Après son arrivée chez le gestionnaire, combien de temps la fiche est
  /// relue de près pour voir la bibliothèque d'Onyx la prendre. Au-delà, la
  /// carte dit que le fichier n'est pas encore vu, sans plus insister.
  static const Duration libraryWait = Duration(minutes: 10);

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

  /// Le compte peut relancer un import échoué. Null tant que ses droits
  /// n'ont pas été lus : ils ne le sont que si un import est à relancer.
  bool? _canRetry;

  /// La release dont la relance part, par son identifiant.
  int? _retrying;

  /// Un import échoué, ou un téléchargement terminé que rien n'importe : ce
  /// qu'une relance peut débloquer.
  static bool _retryable(RequestTransfer transfer) =>
      transfer.stage == 'import_failed' || transfer.stage == 'import_unplanned';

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
  void didUpdateWidget(RequestProgressPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // La bibliothèque vient de prendre le titre (ou l'inverse) : le pas du
    // sondage n'est plus le même.
    if (oldWidget.available != widget.available) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Arrivée chez le gestionnaire depuis moins de
  /// [RequestProgressPanel.libraryWait].
  static bool _isFresh(RequestFinishedTransfer finished) {
    final at = finished.importedAt;
    return at != null &&
        DateTime.now().difference(at) < RequestProgressPanel.libraryWait;
  }

  /// Une release vient d'arriver et la bibliothèque d'Onyx ne l'a pas
  /// encore : la fiche est relue de près jusqu'à ce qu'elle la voie.
  bool _awaitsLibrary(RequestProgress? progress) =>
      !widget.available && (progress?.finished.any(_isFresh) ?? false);

  /// Le pas voulu : de près pendant un import, un peu moins tant qu'une
  /// release est en route ou qu'on attend la bibliothèque, tranquille sinon.
  /// Null quand il n'y a plus rien à sonder.
  Duration? get _wanted {
    final progress = _progress;
    final transfers = progress?.transfers ?? const <RequestTransfer>[];
    if (transfers.any((transfer) =>
        transfer.step == RequestTransferStep.importing &&
        transfer.state == RequestTransferState.active)) {
      return widget.importInterval;
    }
    if (transfers
        .any((transfer) => transfer.state != RequestTransferState.failed)) {
      return widget.activeInterval;
    }
    if (_awaitsLibrary(progress)) return widget.activeInterval;
    // Le titre est là et rien n'est en route : le récap d'une release arrivée
    // ne bouge plus, il n'y a plus rien à relire.
    if (widget.available && _loaded && (progress == null || progress.isIdle)) {
      return null;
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
    return [
      for (final transfer in progress.transfers)
        '${transfer.id}:${transfer.stage}',
      // Une release qui arrive change de liste : la fiche a changé d'état.
      for (final finished in progress.finished) '${finished.id}:done',
      if (progress.transfers.isEmpty && !progress.isIdle)
        '${progress.download == null ? 0 : 1}:${progress.imports.length}',
    ].join(',');
  }

  Future<void> _refresh() async {
    if (_busy) return;
    _busy = true;
    final provider = context.read<MediaRequestsProvider>();
    RequestProgress? progress;
    try {
      progress = await provider.loadProgress(widget.tmdbId, widget.mediaType);
    } catch (error) {
      // MediaHub n'a pas répondu (lent, injoignable) : la carte garde ce
      // qu'elle montrait, et le sondage suivant réessaie. Une lecture ratée
      // ne dit pas que plus rien n'est en route.
      debugPrint('RequestProgressPanel: suivi illisible ($error)');
      _busy = false;
      if (mounted) _schedule();
      return;
    }
    _busy = false;
    if (!mounted) return;
    // Un import à relancer : les droits du compte disent s'il peut le faire.
    if (_canRetry == null && (progress?.transfers.any(_retryable) ?? false)) {
      unawaited(_loadRights(provider));
    }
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
    // Arrivé chez le gestionnaire, pas encore dans la bibliothèque d'Onyx :
    // la fiche se relit à chaque sondage pour le voir dès qu'il y est.
    final awaiting = _awaitsLibrary(progress);
    _shape = shape;
    _loaded = true;
    setState(() => _progress = progress);
    _schedule();
    if (changed || settling || awaiting) widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final message = widget.waitingMessage;
    final labels = MediaQuery.sizeOf(context).width >=
        RequestProgressPanel.labelsFromScreen;
    final List<Widget> inFlight = progress == null
        ? const []
        : progress.transfers.isNotEmpty
            ? _transferCards(progress.transfers, labels)
            : _summaryCards(progress, labels);
    final arrived = progress?.finished ?? const <RequestFinishedTransfer>[];
    // Rien n'est en route et le compagnon dit pourquoi : le parcours
    // s'arrête entre « Demandé » et « Téléchargement », la raison dessous.
    final waits = inFlight.isEmpty && message != null;
    if (inFlight.isEmpty && arrived.isEmpty && !waits) {
      return const SizedBox.shrink();
    }
    // Ce qui est arrivé depuis peu reste là, sous ce qui est encore en route.
    final room = RequestProgressPanel.maxShown - inFlight.length;
    final finished = arrived.take(room < 1 ? 1 : room).toList(growable: false);
    final hidden = arrived.length - finished.length;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 580),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (waits)
            _JourneyCard(
              label: tr('En attente'),
              steps: RequestTimeline.waitingSteps(),
              progress: 0,
              details: const [],
              waiting: message,
              labels: labels,
            ),
          ...inFlight,
          for (final item in finished) _finishedCard(item, labels),
          if (hidden > 0)
            _more(trPlural(
              hidden,
              '+ {0} autre release arrivée depuis peu',
              '+ {0} autres releases arrivées depuis peu',
            )),
        ],
      ),
    );
  }

  Widget _more(String text) => Padding(
        padding: const EdgeInsets.only(top: 10, left: 4),
        child: Text(
          text,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: AppType.footnote,
          ),
        ),
      );

  /// Une carte par release, comme MediaHub les range (l'import d'abord).
  List<Widget> _transferCards(List<RequestTransfer> transfers, bool labels) {
    final shown = transfers.take(RequestProgressPanel.maxShown).toList();
    final hidden = transfers.length - shown.length;
    return [
      for (final transfer in shown) _transferCard(transfer, labels),
      if (hidden > 0)
        _more(trPlural(
          hidden,
          '+ {0} autre release en route',
          '+ {0} autres releases en route',
        )),
    ];
  }

  /// Une release arrivée : ses étapes franchies et le temps mis à chacune.
  /// La dernière, « Disponible », suit la bibliothèque d'Onyx : en cours tant
  /// qu'elle indexe le fichier, franchie quand le titre est lisible.
  Widget _finishedCard(RequestFinishedTransfer finished, bool labels) {
    final indexed = widget.available;
    final fresh = _isFresh(finished);
    final String label;
    final RequestStepState library;
    if (indexed) {
      label = tr('Disponible');
      library = RequestStepState.done;
    } else if (fresh) {
      label = tr('Ajout à la bibliothèque');
      library = RequestStepState.active;
    } else {
      label = tr('Importé');
      library = RequestStepState.waiting;
    }
    return _JourneyCard(
      unit: RequestTransferWords.unitLabel(finished.season, finished.episode),
      title: finished.releaseName,
      label: label,
      steps: RequestTimeline.finishedSteps(library),
      progress: 0,
      details: RequestTransferWords.recap(finished),
      note: indexed || fresh
          ? RequestTransferWords.arrived(finished)
          : tr('Onyx ne voit pas encore le fichier dans sa bibliothèque.'),
      origin: RequestTransferWords.finishedOrigin(finished),
      done: indexed,
      labels: labels,
    );
  }

  Future<void> _loadRights(MediaRequestsProvider provider) async {
    final access = await provider.loadAccess();
    if (mounted) setState(() => _canRetry = access.canRetryImport);
  }

  /// Relance l'import d'une release : le gestionnaire le remet en file, et le
  /// suivi le montre tourner au sondage suivant.
  Future<void> _retryImport(RequestTransfer transfer) async {
    if (_retrying != null) return;
    final provider = context.read<MediaRequestsProvider>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _retrying = transfer.id);
    try {
      await provider.retryImport(transfer.id);
      messenger
          .showSnackBar(SnackBar(content: Text(tr('Import relancé.'))));
      // La fiche a pu être quittée pendant l'appel : plus rien à relire.
      if (mounted) unawaited(_refresh());
    } catch (error) {
      // Le compagnon dit pourquoi il refuse (droit, plus rien à relancer) :
      // son message passe tel quel.
      final data = error is DioException ? error.response?.data : null;
      final message = data is Map && data['error'] is String
          ? data['error'] as String
          : tr('L’import n’a pas pu être relancé.');
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _retrying = null);
    }
  }

  Widget _transferCard(RequestTransfer transfer, bool labels) {
    final words = RequestTransferWords.of(transfer);
    final retry = _canRetry == true && _retryable(transfer);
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
      // Qui règle le serveur relance d'ici un import échoué, une fois sa
      // cause levée (chemin, place, droits).
      action: !retry
          ? null
          : TextButton.icon(
              onPressed:
                  _retrying == null ? () => _retryImport(transfer) : null,
              icon: const Icon(AppIcons.refresh, size: 16),
              label: Text(tr('Relancer l’import')),
            ),
    );
  }

  /// Une taille déjà mise en forme par le compagnon, et lisible.
  static bool _readable(String size) =>
      size.isNotEmpty && !size.contains('NaN') && !size.contains('undefined');

  /// Le résumé d'un compagnon qui ne détaille pas ses releases (Radarr,
  /// Sonarr, Seerr, un MediaHub plus ancien) : un téléchargement, des
  /// imports, sur le même parcours.
  List<Widget> _summaryCards(RequestProgress progress, bool labels) {
    final download = progress.download;
    // Un compagnon d'avant le suivi par release compte pour entier un
    // téléchargement terminé qui attend son import : sa barre « 100 % », sans
    // titre ni vitesse, doublait la carte de l'import. À 100 %, il n'est plus
    // au téléchargement.
    final downloaded = download != null && download.progress >= 100;
    return [
      if (download != null && !downloaded)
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
        )
      else if (download != null && progress.imports.isEmpty)
        _JourneyCard(
          title: download.releaseTitle,
          label: tr('En attente d’import'),
          steps: RequestTimeline.transferSteps(
              RequestTransferStep.importing, RequestTransferState.waiting),
          progress: 0,
          details: [tr('le téléchargement est terminé')],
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
            // Un MediaHub d'avant écrivait « NaN undefined » pour zéro octet.
            if (_readable(item.sizeDone) && _readable(item.size))
              tr('{0} sur {1}', [item.sizeDone, item.size])
            else if (_readable(item.size))
              item.size,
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
    this.waiting,
    this.note,
    this.origin,
    this.failed = false,
    this.done = false,
    this.action,
  });

  /// Ce qu'on peut faire de la release d'ici : relancer un import échoué.
  final Widget? action;

  /// « S02E05 » ou « Saison 2 » ; null pour un film.
  final String? unit;
  final String? title;

  /// L'étape en quelques mots : « Téléchargement », « Copie », « Bloqué »…
  final String label;
  final List<RequestStep> steps;

  /// De 0 à 1 : l'avancement de l'étape en cours.
  final double progress;
  final List<String> details;

  /// Pourquoi rien ne se télécharge encore, sous le parcours arrêté.
  final String? waiting;

  /// Le fichier en cours de copie, ou la raison d'un blocage ou d'un échec.
  final String? note;

  /// L'indexeur, le client et le protocole.
  final String? origin;
  final bool failed;

  /// Tout est franchi : la release est arrivée et le titre est lisible.
  final bool done;
  final bool labels;

  @override
  Widget build(BuildContext context) {
    final ink = failed
        ? AppColors.error
        : done
            ? AppColors.success
            : AppColors.warning;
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
                    color: ink,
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
          if (waiting case final reason?) ...[
            const SizedBox(height: 10),
            // Sur la fiche, la raison se lit entière : ce qui bloque, la
            // date attendue, puis la prochaine recherche.
            RequestWaitingNote(
              message: reason,
              dotCenter: RequestJourneyTrack.firstDotCenter(labels: labels),
              maxLines: 6,
            ),
          ],
          if (note case final noteText?) ...[
            const SizedBox(height: 4),
            Text(
              noteText,
              maxLines: 3,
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
          if (action case final button?) ...[
            const SizedBox(height: 6),
            button,
          ],
        ],
      ),
    );
  }
}
