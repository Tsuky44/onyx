import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../providers/calendar_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/app_network_image.dart';
import '../calendar_entry_launch.dart';
import 'calendar_poster_ambient.dart';

/// Utilitaires de formatage et briques visuelles partagés par les vues du
/// calendrier (Agenda, Programme, Mois, Affiche).
abstract final class CalendarFormat {
  static String weekdayShort(int weekday) {
    final labels = [
      tr('lun.'),
      tr('mar.'),
      tr('mer.'),
      tr('jeu.'),
      tr('ven.'),
      tr('sam.'),
      tr('dim.'),
    ];
    return labels[(weekday - 1).clamp(0, 6)];
  }

  static String weekdayFull(int weekday) {
    final labels = [
      tr('Lundi'),
      tr('Mardi'),
      tr('Mercredi'),
      tr('Jeudi'),
      tr('Vendredi'),
      tr('Samedi'),
      tr('Dimanche'),
    ];
    return labels[(weekday - 1).clamp(0, 6)];
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  static String monthShort(int month) {
    final labels = [
      tr('janv.'),
      tr('févr.'),
      tr('mars'),
      tr('avr.'),
      tr('mai'),
      tr('juin'),
      tr('juil.'),
      tr('août'),
      tr('sept.'),
      tr('oct.'),
      tr('nov.'),
      tr('déc.'),
    ];
    return labels[(month - 1).clamp(0, 11)];
  }

  static String monthFull(int month) {
    final labels = [
      tr('Janvier'),
      tr('Février'),
      tr('Mars'),
      tr('Avril'),
      tr('Mai'),
      tr('Juin'),
      tr('Juillet'),
      tr('Août'),
      tr('Septembre'),
      tr('Octobre'),
      tr('Novembre'),
      tr('Décembre'),
    ];
    return labels[(month - 1).clamp(0, 11)];
  }

  static String dayHeader(DateTime day, DateTime today) {
    final n = day.difference(today).inDays;
    if (n == 0) return tr('Aujourd’hui');
    if (n == 1) return tr('Demain');
    return tr('{0} {1} {2}', [
      _capitalize(weekdayShort(day.weekday)),
      day.day,
      monthShort(day.month),
    ]);
  }

  /// Ex. « Mardi 1 déc. » ou « Aujourd’hui » pour le compteur du bandeau.
  static String fullDayDate(DateTime day, DateTime today) {
    final n = day.difference(today).inDays;
    if (n == 0) return tr('Aujourd’hui');
    if (n == 1) return tr('Demain');
    return tr('{0} {1} {2}', [
      weekdayFull(day.weekday),
      day.day,
      monthShort(day.month),
    ]);
  }

  /// Libellé compact d'une plage de jours sans sortie dans Programme.
  static String gapLabel(DateTime start, DateTime end, DateTime today) {
    if (start == end) {
      if (start == today) return tr('Aujourd’hui · rien de prévu');
      return tr('{0} {1} · rien de prévu', [
        _capitalize(weekdayShort(start.weekday)),
        start.day,
      ]);
    }
    if (start.month == end.month) {
      return tr('{0} {1} au {2} {3} · rien de prévu', [
        _capitalize(weekdayShort(start.weekday)),
        start.day,
        weekdayShort(end.weekday),
        end.day,
      ]);
    }
    return tr('{0} {1} {2} au {3} {4} {5} · rien de prévu', [
      _capitalize(weekdayShort(start.weekday)),
      start.day,
      monthShort(start.month),
      weekdayShort(end.weekday),
      end.day,
      monthShort(end.month),
    ]);
  }

  static String shortDayLabel(CalendarEntry entry, DateTime today) {
    final n = entry.date.difference(today).inDays;
    if (n == 0) {
      final t = entry.timeLabel;
      if (t != null && t.compareTo('18') > 0) return tr('Ce soir');
      return tr('Aujourd’hui');
    }
    if (n == 1) return tr('Demain');
    return tr('{0} {1}', [
      _capitalize(weekdayShort(entry.date.weekday)),
      entry.date.day,
    ]);
  }

  static String relativeInDays(DateTime day, DateTime today) {
    final n = day.difference(today).inDays;
    if (n == 0) return tr('Aujourd’hui');
    if (n == 1) return tr('Demain');
    if (n == -1) return tr('Hier');
    if (n > 1) return tr('dans {0} jours', [n]);
    return tr('il y a {0} jours', [-n]);
  }

  static String rangeLabel(DateTime start, DateTime end) {
    if (start.month == end.month) {
      return tr('{0} – {1} {2}', [start.day, end.day, monthShort(end.month)]);
    }
    return tr('{0} {1} – {2} {3}', [
      start.day,
      monthShort(start.month),
      end.day,
      monthShort(end.month),
    ]);
  }

  /// Libellé de la pastille : « Prêt à regarder » quand l'épisode est déjà
  /// sur le serveur, sinon la raison de sa présence dans le calendrier.
  /// « Disponible » et « Sur le serveur » se lisaient pareil, et « En cours »
  /// se confondait avec une série encore diffusée.
  static String sourceLabel(CalendarSource source, {bool ready = false}) {
    if (ready) return tr('Prêt à regarder');
    return switch (source) {
      CalendarSource.watching => tr('Vous regardez'),
      CalendarSource.followed => tr('Vous suivez'),
      CalendarSource.request => tr('Votre demande'),
      CalendarSource.server => tr('Dans la bibliothèque'),
    };
  }

  /// Phrase d'explication de la pastille, en info-bulle.
  static String sourceHint(CalendarSource source, {bool ready = false}) {
    if (ready) {
      return tr('Déjà sur le serveur : vous pouvez le lancer.');
    }
    return switch (source) {
      CalendarSource.watching =>
        tr('Ajoutée d’office : vous avez regardé cette série cette année.'),
      CalendarSource.followed => tr('Vous avez choisi de suivre cette série.'),
      CalendarSource.request => tr('Vous avez demandé ce titre.'),
      CalendarSource.server =>
        tr('Ajoutée d’office : la série est dans la bibliothèque et reçoit '
            'encore des épisodes.'),
    };
  }

  static String whyLabel(CalendarSource source) => switch (source) {
        CalendarSource.watching => tr('Vous regardez'),
        CalendarSource.followed => tr('Suivie par vous'),
        CalendarSource.request => tr('Demandé par vous'),
        CalendarSource.server => tr('Dans la bibliothèque'),
      };

  /// Le vert est réservé à « Prêt à regarder » : une série de la bibliothèque
  /// dont l'épisode n'est pas encore arrivé n'est pas lisible.
  static Color sourceColor(CalendarSource source, {bool ready = false}) {
    if (ready) return AppColors.success;
    return switch (source) {
      CalendarSource.request => AppColors.accentMuted,
      CalendarSource.watching => AppColors.textPrimary,
      CalendarSource.followed => AppColors.textSecondary,
      CalendarSource.server => AppColors.textMuted,
    };
  }
}

/// Regroupe les sorties d'une journée par œuvre (`showId`), dans l'ordre de
/// leur première apparition.
///
/// Une série diffusée en bloc (sept épisodes le même jour) remplissait une
/// case du Mois de lignes identiques et poussait les autres titres sous
/// « 4 autres » : une ligne par œuvre, avec son nombre d'épisodes.
List<List<CalendarEntry>> groupCalendarEntriesByShow(
  List<CalendarEntry> entries,
) {
  final groups = <String, List<CalendarEntry>>{};
  for (final entry in entries) {
    groups.putIfAbsent(entry.showId, () => []).add(entry);
  }
  return groups.values.toList(growable: false);
}

/// Retourne le dégradé factice fidèle à la maquette pour un titre donné.
List<Color> calendarHueGradient(double hue) {
  final h1 = hue % 360;
  final h2 = (hue + 28) % 360;
  final h3 = (hue + 40) % 360;
  return [
    HSLColor.fromAHSL(1, h1, 0.42, 0.36).toColor(),
    HSLColor.fromAHSL(1, h2, 0.46, 0.14).toColor(),
    HSLColor.fromAHSL(1, h3, 0.40, 0.08).toColor(),
  ];
}

/// Affiche 2:3 ou vignette 16:9 d'une entrée du calendrier (image réseau si
/// disponible, repli optionnel sur une affiche 2:3 centrée sans recadrage dans
/// les vignettes 16:9, ou dégradé Quiet Premium).
class CalendarPoster extends StatelessWidget {
  const CalendarPoster({
    super.key,
    required this.title,
    required this.hue,
    this.posterUrl,
    this.fallbackPosterUrl,
    this.serverBaseUrl,
    this.tmdbTargetSize,
    this.aspectRatio = 2 / 3,
    this.borderRadius = 10,
    this.showTitleOverlay = false,
    this.showPlayBadge = false,
    this.onPlayTap,
    this.badgeLabel,
    this.compactOverlay = false,
  });

  final String title;
  final double hue;
  final String? posterUrl;

  /// Affiche 2:3 centrée sans recadrage lorsqu'une vignette 16:9 n'a pas de
  /// fond paysage (`backdropUrl == null`).
  final String? fallbackPosterUrl;
  final String? serverBaseUrl;

  /// Plafond TMDB demandé avant adaptation par [AppNetworkImage] (ex. `w780`
  /// pour des vignettes 16:9 dont le flux n'envoie que `w300`).
  final String? tmdbTargetSize;
  final double aspectRatio;
  final double borderRadius;
  final bool showTitleOverlay;
  final bool showPlayBadge;
  final VoidCallback? onPlayTap;
  final String? badgeLabel;
  final bool compactOverlay;

  @override
  Widget build(BuildContext context) {
    final base = serverBaseUrl ??
        Provider.of<CalendarProvider?>(context, listen: false)
            ?.apiClient
            .baseUrl;
    var resolved = posterUrl != null
        ? resolvePosterUrl(posterUrl, serverBaseUrl: base)
        : null;
    if (resolved != null && tmdbTargetSize != null) {
      resolved = tmdbSizedUrl(resolved, tmdbTargetSize!);
    }
    final fallbackResolved = resolved == null && fallbackPosterUrl != null
        ? resolvePosterUrl(fallbackPosterUrl, serverBaseUrl: base)
        : null;
    final colors = calendarHueGradient(hue);

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                  stops: const [0.0, 0.7, 1.0],
                ),
              ),
            ),
            if (resolved != null)
              AppNetworkImage(
                url: resolved,
                fit: BoxFit.cover,
                errorWidget: const SizedBox.shrink(),
              )
            else if (fallbackResolved != null) ...[
              CalendarPosterAmbient(url: fallbackResolved),
              Padding(
                padding: EdgeInsets.symmetric(
                  vertical: aspectRatio > 1 ? 8 : 6,
                  horizontal: 10,
                ),
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: AspectRatio(
                        aspectRatio: 2 / 3,
                        child: AppNetworkImage(
                          url: fallbackResolved,
                          fit: BoxFit.cover,
                          errorWidget: const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (badgeLabel != null && badgeLabel!.isNotEmpty)
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badgeLabel!.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.micro,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            if (showTitleOverlay)
              Positioned(
                left: compactOverlay ? 6 : 8,
                right: compactOverlay ? 6 : 8,
                bottom: compactOverlay ? 6 : 8,
                child: Text(
                  title.toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compactOverlay ? AppType.micro : AppType.caption,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    letterSpacing: 0.3,
                    color: AppColors.textPrimary.withValues(alpha: 0.94),
                    shadows: [
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.65),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
              ),
            if (showPlayBadge)
              Positioned(
                right: onPlayTap != null ? 4 : 8,
                bottom: onPlayTap != null ? 4 : 8,
                child: _PlayCircleBadge(
                  title: title,
                  onTap: onPlayTap,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlayCircleBadge extends StatelessWidget {
  const _PlayCircleBadge({required this.title, this.onTap});

  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: 26,
      height: 26,
      decoration: const BoxDecoration(
        color: AppColors.textPrimary,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: const Icon(
        AppIcons.play,
        size: 12,
        color: AppColors.background,
      ),
    );
    if (onTap == null) return badge;
    return Tooltip(
      message: tr('Lire {0}', [title]),
      child: Semantics(
        button: true,
        label: tr('Lire {0}', [title]),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: badge,
            ),
          ),
        ),
      ),
    );
  }
}

/// Point coloré indiquant la provenance / disponibilité d'une sortie.
class CalendarSourceDot extends StatelessWidget {
  const CalendarSourceDot({
    super.key,
    required this.source,
    this.ready = false,
    this.size = 7,
  });

  final CalendarSource source;
  final bool ready;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: CalendarFormat.sourceColor(source, ready: ready),
        shape: BoxShape.circle,
      ),
    );
  }
}

/// Pastille de statut / provenance d'une sortie (« Prêt à regarder », ou la
/// raison de sa présence : « Vous regardez », « Vous suivez », « Votre
/// demande », « Dans la bibliothèque »), expliquée en info-bulle.
class CalendarSourcePill extends StatelessWidget {
  const CalendarSourcePill({
    super.key,
    required this.source,
    this.ready = false,
  });

  final CalendarSource source;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final label = CalendarFormat.sourceLabel(source, ready: ready);
    final isRequest = !ready && source == CalendarSource.request;
    final textColor = CalendarFormat.sourceColor(source, ready: ready);
    final bgColor = isRequest
        ? AppColors.request.withValues(alpha: 0.16)
        : AppColors.glassFill;
    final borderColor = isRequest
        ? AppColors.request.withValues(alpha: 0.35)
        : AppColors.glassBorder;

    return Tooltip(
      message: CalendarFormat.sourceHint(source, ready: ready),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CalendarSourceDot(source: source, ready: ready, size: 6),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bouton rond en verre utilisé dans l'en-tête Agenda (« Gérer les séries
/// suivies ») et la barre bureau.
class CalendarRoundIconButton extends StatelessWidget {
  const CalendarRoundIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
    this.iconSize = 18,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(size / 2),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: AppColors.glassFill,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.glassBorder),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: iconSize, color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

/// Puce cliquable (« Tout » / « Séries » / « Films » / « Demandés »).
class CalendarChip extends StatelessWidget {
  const CalendarChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? AppColors.textPrimary : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? AppColors.textPrimary : AppColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: AnimatedContainer(
            duration: AppMotion.fade(context, AppMotion.micro),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
                color:
                    selected ? AppColors.background : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ouvre la fiche d'une sortie (voir [openCalendarEntry]).
void notifyCalendarEntryTap(BuildContext context, CalendarEntry entry) {
  openCalendarEntry(context, entry);
}
