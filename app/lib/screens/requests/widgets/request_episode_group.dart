import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../request_stage.dart';
import '../request_transfer_words.dart';
import 'request_tv_target.dart';

/// Où en est un épisode dans le groupe : ce que compte la ligne du résumé.
enum RequestEpisodePhase { downloading, importing, arrived, failed }

/// Un épisode d'une série téléchargée épisode par épisode, tel que le
/// panneau du suivi le lit d'une release en route ou arrivée.
class RequestEpisodeLine {
  const RequestEpisodeLine({
    required this.season,
    required this.episode,
    required this.label,
    required this.phase,
    required this.state,
    this.progress = 0,
    this.details = const [],
    this.note,
    this.action,
  });

  final int season;

  /// Null pour une saison entière prise d'un bloc au milieu des épisodes.
  final int? episode;

  /// L'étape en quelques mots, les mêmes que sur la carte d'une release.
  final String label;
  final RequestEpisodePhase phase;

  /// Comment va l'étape : sa couleur, comme un point du parcours.
  final RequestStepState state;

  /// De 0 à 1 : l'avancement de l'étape en cours.
  final double progress;
  final List<String> details;

  /// Le fichier en cours de copie, ou la raison d'un blocage ou d'un échec.
  final String? note;

  /// Relancer un import échoué, pour qui règle le serveur.
  final Widget? action;

  String get unit => RequestTransferWords.unitLabel(season, episode)!;

  /// Où en est l'épisode sur tout son chemin, de 0 à 1 : la première moitié
  /// pour le téléchargement, la seconde pour l'import. Un dessin, pas une
  /// mesure : il ne sert qu'au segment de l'épisode dans le résumé.
  double get journey => switch (phase) {
        RequestEpisodePhase.arrived || RequestEpisodePhase.failed => 1,
        RequestEpisodePhase.downloading => progress.clamp(0, 1) / 2,
        RequestEpisodePhase.importing => 0.5 + progress.clamp(0, 1) / 2,
      };

  Color get ink => switch (state) {
        RequestStepState.done => AppColors.success,
        RequestStepState.failed => AppColors.error,
        _ => AppColors.warning,
      };
}

/// Une série téléchargée épisode par épisode, en un seul bloc.
///
/// sorraa prend souvent une release par épisode : le suivi en rendait autant
/// de cartes, qui arrivaient l'une après l'autre et poussaient la fiche vers
/// le bas. Replié, le bloc dit combien d'épisodes sont où et montre un
/// segment par épisode ; déplié, une ligne par épisode, son étape, sa barre
/// et ses chiffres.
class RequestEpisodeGroup extends StatefulWidget {
  const RequestEpisodeGroup({super.key, required this.lines});

  /// Rangées par saison puis par épisode.
  final List<RequestEpisodeLine> lines;

  @override
  State<RequestEpisodeGroup> createState() => _RequestEpisodeGroupState();
}

class _RequestEpisodeGroupState extends State<RequestEpisodeGroup> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  /// « Saison 2 · 10 épisodes », ou le seul compte sur plusieurs saisons.
  String _title() {
    final lines = widget.lines;
    final seasons = {for (final line in lines) line.season};
    final count = trPlural(lines.length, '{0} épisode', '{0} épisodes');
    if (seasons.length != 1) return count;
    return tr('Saison {0} · {1}', [seasons.single, count]);
  }

  /// Combien d'épisodes en sont à chaque étape, ce qui avance d'abord.
  String _counts() {
    int count(RequestEpisodePhase phase) =>
        widget.lines.where((line) => line.phase == phase).length;
    final downloading = count(RequestEpisodePhase.downloading);
    final importing = count(RequestEpisodePhase.importing);
    final arrived = count(RequestEpisodePhase.arrived);
    final failed = count(RequestEpisodePhase.failed);
    return [
      if (downloading > 0)
        trPlural(downloading, '{0} en téléchargement', '{0} en téléchargement'),
      if (importing > 0) trPlural(importing, '{0} en import', '{0} en import'),
      if (arrived > 0) trPlural(arrived, '{0} arrivé', '{0} arrivés'),
      if (failed > 0) trPlural(failed, '{0} en échec', '{0} en échec'),
    ].join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    final arrived =
        lines.where((line) => line.phase == RequestEpisodePhase.arrived).length;
    final done = lines.every((line) => line.state == RequestStepState.done);
    final radius = BorderRadius.circular(14);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.footnote,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                tr('{0} sur {1} arrivés', [arrived, lines.length]),
                style: TextStyle(
                  color: done ? AppColors.success : AppColors.warning,
                  fontWeight: FontWeight.w700,
                  fontSize: AppType.footnote,
                ),
              ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: _open ? 0.5 : 0,
                duration: AppMotion.move(context),
                curve: AppMotion.curve,
                child: const Icon(
                  AppIcons.expand,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ExcludeSemantics(child: _Segments(lines: lines)),
          const SizedBox(height: 10),
          Text(
            _counts(),
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: AppType.footnote,
            ),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: radius,
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            label:
                _open ? tr('Replier les épisodes') : tr('Déplier les épisodes'),
            child: RequestTvTarget(
              onSelect: _toggle,
              borderRadius: radius,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: radius,
                  canRequestFocus: RequestTvTarget.inkFocusable(context),
                  onTap: _toggle,
                  child: header,
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: AppMotion.move(context),
            curve: AppMotion.curve,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final line in lines) _EpisodeRow(line: line),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Un segment par épisode, rempli d'autant qu'il a fait de son chemin.
class _Segments extends StatelessWidget {
  const _Segments({required this.lines});

  final List<RequestEpisodeLine> lines;

  @override
  Widget build(BuildContext context) {
    // Une saison de vingt épisodes tient sur un téléphone : l'écart se
    // resserre plutôt que de passer à la ligne.
    final gap = lines.length > 16 ? 2.0 : 4.0;
    return SizedBox(
      height: 6,
      child: Row(
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(child: _Bar(value: lines[i].journey, color: lines[i].ink)),
          ],
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color, this.height = 6});

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: AppColors.border),
            FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: value.clamp(0, 1).toDouble(),
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un épisode déplié : son numéro, son étape, sa barre, ses chiffres.
class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({required this.line});

  final RequestEpisodeLine line;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(
      color: AppColors.textMuted,
      fontSize: AppType.footnote,
    );
    final failed = line.phase == RequestEpisodePhase.failed;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            label: tr('{0} : {1}', [line.unit, line.label]),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      line.unit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: AppType.footnote,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _Bar(
                      // Une étape finie ou en échec se lit pleine.
                      value: line.phase == RequestEpisodePhase.downloading ||
                              line.phase == RequestEpisodePhase.importing
                          ? line.progress
                          : 1,
                      color: line.ink,
                      height: 4,
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Bornée comme sur la carte d'une release : un libellé long
                  // ne pousse pas la barre hors de la ligne.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 170),
                    child: Text(
                      line.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: line.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: AppType.footnote,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (line.details.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 64),
              child: Text(line.details.join(' • '), style: muted),
            ),
          ],
          if (line.note case final note?) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 64),
              child: Text(
                note,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: failed ? muted.copyWith(color: AppColors.error) : muted,
              ),
            ),
          ],
          if (line.action case final button?)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 56, top: 2),
              child: button,
            ),
        ],
      ),
    );
  }
}
