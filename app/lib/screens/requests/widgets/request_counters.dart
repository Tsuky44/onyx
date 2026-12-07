import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/my_request.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_region.dart';
import 'request_tv_target.dart';

/// Les familles de « Mes demandes » : ce que chaque compteur compte, et ce
/// que la liste garde quand on le touche.
enum RequestBucket {
  all,

  /// En attente d'une décision.
  pending,

  /// Approuvée, en téléchargement, ou arrivée en partie.
  active,
  available,
  declined;

  /// La famille d'une demande, d'après son statut.
  static RequestBucket of(MyRequest request) => switch (request.status) {
        MyRequestStatus.pending => RequestBucket.pending,
        MyRequestStatus.approved ||
        MyRequestStatus.processing ||
        MyRequestStatus.partial =>
          RequestBucket.active,
        MyRequestStatus.available => RequestBucket.available,
        MyRequestStatus.declined => RequestBucket.declined,
      };

  bool holds(MyRequest request) =>
      this == RequestBucket.all || of(request) == this;
}

/// Les compteurs en tête de « Mes demandes » : combien de demandes dans chaque
/// famille, et un filtre au toucher.
///
/// La liste mêlait tout dans l'ordre d'arrivée : pour retrouver ce qui
/// attendait une décision, il fallait la parcourir. Une famille vide n'a pas
/// de compteur, sauf celle qu'on regarde.
class RequestCounters extends StatelessWidget {
  const RequestCounters({
    super.key,
    required this.requests,
    required this.selected,
    required this.onSelected,
    required this.pendingLabel,
  });

  final List<MyRequest> requests;
  final RequestBucket selected;
  final ValueChanged<RequestBucket> onSelected;

  /// « À approuver » pour qui modère, « En attente » pour qui a demandé.
  final String pendingLabel;

  static const double _minTile = 132;
  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    int count(RequestBucket bucket) => requests.where(bucket.holds).length;
    final tiles = [
      for (final (bucket, label, tint) in [
        (RequestBucket.all, tr('Toutes'), null),
        (RequestBucket.pending, pendingLabel, AppColors.warning),
        (RequestBucket.active, tr('En cours'), AppColors.progress),
        (RequestBucket.available, tr('Disponibles'), AppColors.success),
        (RequestBucket.declined, tr('Refusées'), AppColors.error),
      ])
        if (bucket == RequestBucket.all ||
            bucket == selected ||
            count(bucket) > 0)
          (bucket: bucket, label: label, tint: tint, count: count(bucket)),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Les compteurs se partagent la largeur ; trop nombreux pour elle,
        // ils gardent leur taille et la rangée défile.
        final shared =
            (constraints.maxWidth - _gap * (tiles.length - 1)) / tiles.length;
        final width = shared < _minTile ? _minTile : shared;
        // Une rangée pour la télécommande : on y entre par « Toutes ». Une
        // demande prend toute la largeur, et Haut depuis elle tombait sur le
        // compteur du milieu.
        return TvRegion.rail(
            child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (index, tile) in tiles.indexed) ...[
                if (index > 0) const SizedBox(width: _gap),
                SizedBox(
                  width: width,
                  child: _CounterTile(
                    label: tile.label,
                    count: tile.count,
                    tint: tile.tint,
                    selected: tile.bucket == selected,
                    onTap: () => onSelected(tile.bucket),
                  ),
                ),
              ],
            ],
          ),
        ));
      },
    );
  }
}

class _CounterTile extends StatelessWidget {
  const _CounterTile({
    required this.label,
    required this.count,
    required this.tint,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final Color? tint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: tr('{0} : {1}', [label, count]),
      excludeSemantics: true,
      onTap: onTap,
      child: RequestTvTarget(
        onSelect: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            canRequestFocus: RequestTvTarget.inkFocusable(context),
            child: _face(context),
          ),
        ),
      ),
    );
  }

  Widget _face(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.fade(context, AppMotion.micro),
      curve: AppMotion.curve,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected ? AppColors.textPrimary : AppColors.glassBorder,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: const TextStyle(
              fontSize: AppType.title2,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              if (tint != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: tint, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
