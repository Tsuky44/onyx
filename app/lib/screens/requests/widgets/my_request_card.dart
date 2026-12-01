import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/media_request.dart';
import '../../../models/my_request.dart';
import '../../../models/request_transfer.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/long_date.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/status_motion.dart';
import '../request_stage.dart';
import '../request_transfer_words.dart';
import 'request_journey_track.dart';
import 'request_stepper.dart';
import 'request_waiting_note.dart';

/// Ce que la modération propose sur une carte, ou null pour aucune action.
class MyRequestActions {
  const MyRequestActions({this.onApprove, this.onDecline, this.onDelete});

  final VoidCallback? onApprove;
  final VoidCallback? onDecline;
  final VoidCallback? onDelete;

  bool get isEmpty =>
      onApprove == null && onDecline == null && onDelete == null;
}

/// Une demande du compte, à la manière des cartes « Mes demandes » d'OnyxHub
/// (`RequestCard`) : l'affiche à gauche, le type en surtitre, le titre, les
/// saisons demandées et la date de la demande. Avec MediaHub (ADR-0089), la
/// carte dit aussi le statut de chaque saison quand elles diffèrent, la raison
/// d'attente ou le motif de refus, qui a demandé dans la liste de tous les
/// comptes, et les décisions de qui modère.
///
/// Une demande encore en route montre son parcours ([RequestStepper]) au lieu
/// d'une pastille : « Approuvée » ne disait pas ce qui restait à venir. Une
/// demande arrivée depuis peu le garde, ses quatre étapes franchies, avec le
/// temps mis à chacune ([MyRequest.arrived]). Sur
/// une carte large, le parcours prend la droite de la ligne et les décisions
/// le bout ; sur une carte étroite, tout s'empile sous le titre.
class MyRequestCard extends StatelessWidget {
  const MyRequestCard({
    super.key,
    required this.request,
    required this.onTap,
    this.showRequester = false,
    this.actions = const MyRequestActions(),
    this.busy = false,
  });

  final MyRequest request;
  final VoidCallback onTap;

  /// Dans la liste de tous les comptes : qui a demandé.
  final bool showRequester;
  final MyRequestActions actions;

  /// Une décision part : les boutons attendent la réponse.
  final bool busy;

  /// La largeur à partir de laquelle le parcours passe à droite du titre.
  static const double wideFrom = 900;

  /// Les largeurs de carte à partir desquelles les quatre étapes ont leur
  /// nom : empilée, large, et large avec les boutons de décision au bout.
  static const double labelsFromStacked = 660;
  static const double labelsFromWide = 1100;
  static const double labelsFromModerated = 1500;

  /// Une demande qu'on suit encore : en route, ou arrivée depuis peu. Le
  /// compagnon rend alors le temps mis à chaque étape, et la carte garde son
  /// parcours dix heures au lieu de se réduire à « Disponible ».
  bool get _followed => request.isInFlight || request.justArrived;

  /// Le parcours ne se dessine que pour une demande suivie dont les saisons
  /// en sont au même point : sinon chaque saison a sa pastille.
  bool get _showsSteps => _followed && !request.hasMixedSeasons;

  /// Sous le parcours franchi d'une demande arrivée depuis peu : quand elle
  /// est arrivée, et le temps mis à chaque étape puis en tout.
  String? get _recap {
    final arrived = request.arrived;
    if (arrived == null || !request.justArrived) return null;
    final words = RequestTransferWords.arrival(arrived);
    return words.isEmpty ? null : words.join(' • ');
  }

  /// La ligne sous le statut : le motif d'un refus, ou pourquoi rien ne se
  /// télécharge encore.
  String? get _detail {
    if (request.status == MyRequestStatus.declined) {
      final note = request.note;
      return note == null ? tr('Refusée.') : tr('Refusée : {0}', [note]);
    }
    if (request.status == MyRequestStatus.available) return null;
    return request.waitingMessage;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= wideFrom;
        final compact = AppLayout.isCompact(context);
        // Quatre noms sous quatre points demandent 490 px : en dessous, le
        // parcours ne garde que le nom de l'étape en cours. La place se
        // calcule ici, d'après la carte : un LayoutBuilder plus bas ne
        // saurait pas donner sa hauteur à l'IntrinsicHeight qui l'entoure.
        final labelledSteps = constraints.maxWidth >=
            (wide ? (actions.isEmpty ? labelsFromWide : labelsFromModerated)
                : labelsFromStacked);
        // Une demande finie n'a plus rien à suivre : sa carte se fait petite.
        final posterWidth = !_followed
            ? (compact ? 56.0 : 64.0)
            : (compact ? 76.0 : 96.0);
        return Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              // Une demande qui attend une décision se repère dans la liste.
              color: request.awaitsDecision && !actions.isEmpty
                  ? AppColors.warning.withValues(alpha: 0.35)
                  : Colors.white.withValues(alpha: 0.06),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _poster(posterWidth),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          compact ? 14 : 20, 14, compact ? 14 : 20, 12),
                      child: wide
                          ? _wideBody(labelledSteps: labelledSteps)
                          : _stackedBody(compact,
                              labelledSteps: labelledSteps),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(right: 10),
                    child:
                        Icon(AppIcons.chevronRight, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _poster(double width) => SizedBox(
        width: width,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: AppNetworkImage(
            url: request.posterUrl,
            width: width,
            errorWidget: const ColoredBox(
              color: AppColors.surfaceElevated,
              child: Center(
                child: Icon(AppIcons.poster, color: AppColors.textMuted),
              ),
            ),
          ),
        ),
      );

  /// Le titre à gauche, le parcours au milieu, les décisions au bout.
  Widget _wideBody({required bool labelledSteps}) {
    final track = _track(labelledSteps: labelledSteps);
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._identity(compact: false),
              if (_requestedLine case final line?) ...[
                const SizedBox(height: 8),
                line,
              ],
            ],
          ),
        ),
        if (track.isNotEmpty) ...[
          const SizedBox(width: 24),
          Expanded(
            flex: 6,
            child: Align(
              alignment: Alignment.centerLeft,
              // Sur un très grand écran, le parcours ne s'étire pas d'un
              // bord à l'autre : ses étapes restent à portée d'un regard.
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: track,
                ),
              ),
            ),
          ),
        ],
        if (!actions.isEmpty) ...[
          const SizedBox(width: 16),
          _ModerationBar(actions: actions, busy: busy),
        ],
      ],
    );
  }

  Widget _stackedBody(bool compact, {required bool labelledSteps}) {
    final track = _track(labelledSteps: labelledSteps);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ..._identity(compact: compact),
        if (track.isNotEmpty) ...[
          const SizedBox(height: 12),
          ...track,
        ],
        const Spacer(),
        if (_requestedLine case final line?) ...[
          const SizedBox(height: 10),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.06)),
          const SizedBox(height: 8),
          line,
        ],
        if (!actions.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: _ModerationBar(actions: actions, busy: busy),
            ),
          ),
      ],
    );
  }

  /// Le type, le titre, qui a demandé, puis les saisons ou le statut.
  List<Widget> _identity({required bool compact}) {
    final isTv = request.mediaType == RequestMediaType.tv;
    final marks = <Widget>[
      if (request.hasMixedSeasons)
        // Des saisons à des stades différents : une pastille par saison dit
        // lesquelles sont là.
        for (final season in request.seasonStatuses)
          MyRequestStatusPill(
            status: season.status,
            prefix: tr('S{0}', ['${season.number}']),
            showTrack: request.progress == null,
          )
      else ...[
        // Le parcours dit déjà où en est une demande en route.
        if (!_showsSteps) MyRequestStatusPill(status: request.status),
        if (isTv && request.seasons.isNotEmpty)
          _SeasonsChip(seasons: request.seasons),
      ],
    ];
    return [
      _TypeLabel(isTv: isTv),
      const SizedBox(height: 4),
      Text(
        request.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: compact ? AppType.callout : AppType.headline,
          color: AppColors.textPrimary,
          height: 1.2,
        ),
      ),
      if (showRequester && request.requester != null) ...[
        const SizedBox(height: 4),
        Text(
          tr('Demandé par {0}', [request.requester!]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: AppType.caption,
            color: AppColors.textSecondary,
          ),
        ),
      ],
      if (marks.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: marks,
        ),
      ],
    ];
  }

  /// Le parcours, la progression chiffrée et la raison d'attente ou de refus.
  List<Widget> _track({required bool labelledSteps}) {
    // L'avancement de l'étape en cours, téléchargement ou import : le trait
    // du parcours le dessine, la barre du dessous le chiffre.
    final share = RequestTimeline.stepProgress(request);
    final percent = RequestTimeline.stepPercent(request);
    final transfer = request.transfer;
    final importing = transfer?.step == RequestTransferStep.importing;
    final failed = transfer?.state == RequestTransferState.failed;
    return [
      if (_showsSteps)
        RequestStepper(
          status: request.status,
          transfer: transfer,
          waiting: request.waitingMessage != null,
          progress: share,
          labels: labelledSteps,
        ),
      if (share != null && percent != null) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: 5,
                  color: failed ? AppColors.error : AppColors.warning,
                  backgroundColor: AppColors.surfaceHover,
                  semanticsLabel:
                      importing ? tr('Import') : tr('Téléchargement'),
                  // Un nombre nu : l'arbre d'accessibilité refuse « 40 % ».
                  semanticsValue: '$percent',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              tr('{0} %', [percent]),
              style: const TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ],
      if (_recap case final recap?) ...[
        const SizedBox(height: 10),
        Text(
          recap,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: AppType.caption,
            color: AppColors.textSecondary,
          ),
        ),
      ],
      if (_detail case final detail?) ...[
        const SizedBox(height: 10),
        if (request.status == MyRequestStatus.declined)
          Text(
            detail,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppType.caption,
              color: AppColors.error,
            ),
          )
        else if (_showsSteps)
          RequestWaitingNote(
            message: detail,
            dotCenter:
                RequestJourneyTrack.firstDotCenter(labels: labelledSteps),
          )
        else
          RequestWaitingNote(message: detail),
      ],
    ];
  }

  Widget? get _requestedLine {
    final requestedAt = request.requestedAt;
    if (requestedAt == null) return null;
    return Text(
      tr('Ajouté le {0}', [formatLongDate(requestedAt.toLocal())]),
      style: const TextStyle(
        fontSize: AppType.micro,
        color: AppColors.textMuted,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

/// « FILM » / « SÉRIE » en surtitre, la seule touche d'accent de la carte.
class _TypeLabel extends StatelessWidget {
  const _TypeLabel({required this.isTv});

  final bool isTv;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.accentMuted.withValues(alpha: 0.85);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(isTv ? AppIcons.series : AppIcons.movie, size: 12, color: color),
        const SizedBox(width: 5),
        Text(
          (isTv ? tr('Série') : tr('Film')).toUpperCase(),
          style: TextStyle(
            fontSize: AppType.micro,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _SeasonsChip extends StatelessWidget {
  const _SeasonsChip({required this.seasons});

  final List<int> seasons;

  @override
  Widget build(BuildContext context) {
    final label = seasons.length == 1
        ? tr('Saison {0}', ['${seasons.first}'])
        : tr('Saisons {0}', [seasons.join(', ')]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.2)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: AppType.caption,
          fontWeight: FontWeight.w700,
          color: AppColors.accentMuted,
        ),
      ),
    );
  }
}

class _ModerationBar extends StatelessWidget {
  const _ModerationBar({required this.actions, required this.busy});

  final MyRequestActions actions;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    VoidCallback? enabled(VoidCallback? action) => busy ? null : action;
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 4,
      children: [
        if (actions.onDelete != null)
          TextButton.icon(
            onPressed: enabled(actions.onDelete),
            icon: const Icon(AppIcons.delete, size: 18),
            label: Text(tr('Supprimer')),
            style:
                TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
          ),
        if (actions.onDecline != null)
          TextButton.icon(
            onPressed: enabled(actions.onDecline),
            icon: const Icon(AppIcons.close, size: 18),
            label: Text(tr('Refuser')),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
          ),
        if (actions.onApprove != null)
          FilledButton.icon(
            onPressed: enabled(actions.onApprove),
            icon: const Icon(AppIcons.check, size: 18),
            label: Text(tr('Approuver')),
          ),
      ],
    );
  }
}

/// La pastille de statut d'une demande, au code d'OnyxHub : un fond sourd,
/// l'icône seule en couleur, un faisceau qui traverse une fois « Disponible »
/// et une mince barre qui court sous « En cours ». [prefix] la fait précéder
/// de sa saison quand les saisons d'une série diffèrent.
class MyRequestStatusPill extends StatelessWidget {
  const MyRequestStatusPill({
    super.key,
    required this.status,
    this.prefix,
    this.showTrack = true,
  });

  final MyRequestStatus status;
  final String? prefix;

  /// La barre indéterminée sous « En cours ».
  final bool showTrack;

  @override
  Widget build(BuildContext context) {
    final (label, icon, tint) = switch (status) {
      MyRequestStatus.available => (
          tr('Disponible'),
          AppIcons.watched,
          AppColors.success
        ),
      MyRequestStatus.partial => (
          tr('Partiellement disponible'),
          AppIcons.pending,
          AppColors.warning
        ),
      MyRequestStatus.processing => (
          tr('En cours'),
          AppIcons.download,
          AppColors.warning
        ),
      MyRequestStatus.approved => (
          tr('Approuvée'),
          AppIcons.check,
          AppColors.textSecondary
        ),
      MyRequestStatus.pending => (
          tr('En attente'),
          AppIcons.schedule,
          AppColors.warning
        ),
      MyRequestStatus.declined => (
          tr('Refusée'),
          AppIcons.close,
          AppColors.error
        ),
    };
    final available = status == MyRequestStatus.available;
    // La barre court sans fin : en mode léger elle disparaît plutôt que de
    // garder le moteur en train de dessiner (ADR-0086).
    final track = showTrack &&
        status == MyRequestStatus.processing &&
        !AppMotion.reduced(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: available ? 0.06 : 0.04),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Colors.white.withValues(alpha: available ? 0.15 : 0.1),
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: tint),
                const SizedBox(width: 6),
                Text(
                  (prefix == null ? label : '$prefix · $label').toUpperCase(),
                  style: const TextStyle(
                    fontSize: AppType.micro,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            if (available) const Positioned.fill(child: StatusBeam()),
            if (track)
              const Positioned(
                left: 0,
                right: 0,
                bottom: -4,
                child: StatusTrack(),
              ),
          ],
        ),
      ),
    );
  }
}
