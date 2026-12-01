import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../../theme/app_type.dart';
import '../pause_info_content.dart';
import 'pause_clock.dart';

/// Les blocs de la fiche de l'écran de pause, dans l'ordre où ils se lisent,
/// de haut en bas. L'heure n'en est pas : elle a son cadre, en haut de l'image.
enum PauseInfoBlock {
  mark,
  episodeLine,
  title,
  meta,
  tagline,
  overview,
  credits,
}

/// Ce que le titre en pause a à montrer. Un bloc qu'il n'a pas ne prend pas
/// de place : celle-ci revient aux autres.
class PauseInfoBlocks {
  const PauseInfoBlocks({
    this.mark = true,
    this.episodeLine = false,
    this.title = false,
    this.meta = false,
    this.tagline = false,
    this.overview = false,
    this.credits = 0,
    this.next = false,
    this.endClock = false,
  });

  factory PauseInfoBlocks.of(PauseInfoContent content) => PauseInfoBlocks(
        mark: content.logoUrl != null || content.markName != null,
        episodeLine: content.episodeLine != null,
        // Le titre d'un film est son logo, ou son nom à la place du logo.
        title: content.isEpisode,
        meta: content.meta.isNotEmpty || content.ratingLabel != null,
        tagline: content.tagline != null,
        overview: content.overview != null,
        credits: (content.director != null ? 1 : 0) +
            (content.cast != null ? 1 : 0),
        next: content.nextEpisodeTitle != null,
        endClock: content.endClock != null,
      );

  final bool mark;
  final bool episodeLine;
  final bool title;
  final bool meta;
  final bool tagline;
  final bool overview;

  /// Les lignes de générique : réalisation, distribution.
  final int credits;

  /// Un épisode suit celui-ci.
  final bool next;

  /// L'heure à laquelle le titre finirait est connue.
  final bool endClock;
}

/// Un texte de l'écran de pause : sa marche d'[AppType] et son interligne, à
/// l'échelle 1.
class PauseInfoText {
  const PauseInfoText(this.size, this.leading);

  final double size;
  final double leading;

  static const PauseInfoText eyebrow = PauseInfoText(AppType.subhead, 1.4);
  static const PauseInfoText markName = PauseInfoText(AppType.largeTitle, 1.1);
  static const PauseInfoText title = PauseInfoText(AppType.display, 1.18);
  static const PauseInfoText line = PauseInfoText(AppType.callout, 1.4);
  static const PauseInfoText tagline = PauseInfoText(AppType.headline, 1.4);
  static const PauseInfoText overview = PauseInfoText(AppType.headline, 1.5);
  static const PauseInfoText nextLabel = PauseInfoText(AppType.footnote, 1.4);
  static const PauseInfoText nextTitle = PauseInfoText(AppType.headline, 1.25);
  static const PauseInfoText key = PauseInfoText(AppType.subhead, 1.3);

  double fontSize(double scale) => size * scale;

  /// La hauteur d'une ligne, arrondie au pixel du dessus : le moteur de texte
  /// arrondit chacune de ses lignes, et un bloc calculé sans cela débordait de
  /// quelques pixels de la place qu'on lui avait comptée.
  double lineHeight(double scale) => (fontSize(scale) * leading).ceilToDouble();

  TextStyle style(
    double scale, {
    required Color color,
    FontWeight? weight,
    FontStyle? fontStyle,
    double? letterSpacing,
  }) =>
      TextStyle(
        color: color,
        fontSize: fontSize(scale),
        height: lineHeight(scale) / fontSize(scale),
        leadingDistribution: TextLeadingDistribution.even,
        fontWeight: weight,
        fontStyle: fontStyle,
        letterSpacing: letterSpacing == null ? null : letterSpacing * scale,
      );
}

/// Les mesures de l'écran de pause qui ne sont pas du texte, à l'échelle 1.
abstract final class PauseInfoMetrics {
  /// La hauteur du logo, et de son nom écrit sur deux lignes.
  static const double markHeight = 76;
  static const double markMaxWidth = 420;

  static const double columnWidth = 640;

  /// En dessous, la fiche n'est plus lisible : c'est le bloc d'à côté qui
  /// s'efface.
  static const double columnMinWidth = 300;
  static const double columnGap = 40;

  static const double statusWidth = 200;

  /// « En pause » seul, sans la date.
  static const double statusShortWidth = 124;
  static const double statusGap = 8;
  static const double statusLineGap = 4;

  static const double nextWidth = 340;
  static const double nextPadding = 12;
  static const double nextStillWidth = 136;
  static const double nextLabelGap = 6;
  static const double nextMetaGap = 2;

  /// Le jour entre « En pause », en haut, et la carte, en bas.
  static const double cornerGap = 24;

  static const double barHeight = 4;
  static const double barGap = 12;
  static const double footerRow = 27;

  /// Le jour entre la fiche et la barre du temps.
  static const double footerGap = 26;

  /// En dessous, la barre garde le temps restant seul : la touche qui reprend
  /// n'aurait plus sa place à côté.
  static const double hintMinWidth = 420;
  static const double hintWidth = 270;
  static const double creditGap = 4;

  /// Le cadre de l'heure, en fractions de l'image : celui que l'utilisateur a
  /// tracé sur une capture. Son bord gauche est la marge du texte.
  static const double clockTop = 0.053;
  static const double clockBottom = 0.41;
  static const double clockRight = 0.39;

  /// Le jour entre l'heure et la fiche, au moins.
  static const double clockGap = 18;

  /// La hauteur que la fiche laisse à l'heure au-dessus d'elle : une ligne de
  /// chiffres de [size], ou moins si elle ne tenait pas dans [column].
  ///
  /// C'est elle qui décide des blocs qui s'effacent. Elle vient du temps où
  /// l'heure était posée sur la fiche, et n'a pas changé avec son cadre : un
  /// titre garde les mêmes blocs, à la même place.
  static double clockRoom(double size, double column) =>
      (math.min(size, column / 2.6) * 0.86).ceilToDouble();

  /// Le jour au-dessus d'un bloc, quand il n'est pas le premier.
  static double gapAbove(PauseInfoBlock block) => switch (block) {
        PauseInfoBlock.mark => 0,
        PauseInfoBlock.episodeLine => 14,
        PauseInfoBlock.title => 6,
        PauseInfoBlock.meta => 10,
        PauseInfoBlock.tagline ||
        PauseInfoBlock.overview ||
        PauseInfoBlock.credits =>
          12,
      };

  static double statusHeight(int lines, double scale) {
    if (lines <= 0) return 0;
    return PauseInfoText.eyebrow.lineHeight(scale) +
        (lines > 1
            ? statusGap * scale + PauseInfoText.line.lineHeight(scale)
            : 0) +
        (lines > 2
            ? statusLineGap * scale + PauseInfoText.line.lineHeight(scale)
            : 0);
  }

  static double nextHeight(double scale) =>
      // Le filet de la carte, d'un point de chaque côté.
      2 +
      nextPadding * 2 * scale +
      PauseInfoText.nextLabel.lineHeight(scale) +
      nextLabelGap * scale +
      PauseInfoText.nextTitle.lineHeight(scale) * 2 +
      nextMetaGap * scale +
      PauseInfoText.eyebrow.lineHeight(scale);

  static double footerHeight(double scale) =>
      barHeight * scale + barGap * scale + (footerRow * scale).ceilToDouble();
}

/// Un bloc de la fiche à sa place.
class PauseInfoSlot {
  const PauseInfoSlot({
    required this.block,
    required this.rect,
    required this.gap,
    this.lines = 1,
  });

  final PauseInfoBlock block;

  /// La place du bloc quand tous ont toutes leurs lignes. La fiche est posée
  /// sur le bas : un résumé plus court la fait descendre, jamais monter.
  final Rect rect;

  /// Le jour au-dessus, déjà à l'échelle.
  final double gap;

  /// Les lignes auxquelles le texte a droit.
  final int lines;
}

/// Où tombe chaque bloc de l'écran de pause, dans une fenêtre donnée, autour
/// d'une image donnée.
///
/// Tout se place par rapport au **rectangle de l'image affichée**, pas à la
/// fenêtre : sur un écran 5:4 un film large n'occupe qu'une bande, et l'heure
/// posée sur la fenêtre tombait dans la bande noire du haut, invisible. Les
/// tailles suivent l'image aussi : posées en points fixes, elles devenaient
/// minuscules sur un écran 21:9 de 3440 points. Voir
/// `docs/adr/2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md`.
///
/// Quand l'image est trop petite pour tout porter, les blocs s'effacent dans
/// un ordre dit ([_plans]), jamais ne se chevauchent ni ne sortent de
/// l'image : le résumé perd une ligne, la barre du temps descend dans la bande
/// noire du bas s'il y en a une, puis partent l'accroche et le générique, le
/// résumé, la ligne de dates ; l'heure rapetisse, puis partent la saison, le
/// titre de l'épisode, l'heure, et en dernier le logo : il ne reste alors que
/// la barre. La carte de l'épisode suivant et les lignes d'« En pause »
/// s'effacent de leur côté, dès qu'elles ne laisseraient pas à la fiche une
/// colonne lisible.
///
/// L'heure a son cadre, en haut à gauche, qu'elle remplit sans en sortir : la
/// fiche qui monte la pousse, puis la rapetisse ([_clockIn]).
class PauseInfoLayout {
  const PauseInfoLayout._({
    required this.scale,
    required this.slots,
    required this.body,
    required this.clock,
    required this.status,
    required this.statusLines,
    required this.next,
    required this.footer,
    required this.footerInBand,
    required this.showHint,
  });

  factory PauseInfoLayout.of({
    required Size window,
    required Rect picture,
    required PauseInfoBlocks blocks,
    double textScale = 1,
  }) {
    final padX = (picture.width * 0.05).clamp(12.0, 110.0);
    final padY = (picture.height * 0.07).clamp(10.0, 80.0);
    final inner = Rect.fromLTRB(
      picture.left + padX,
      picture.top + padY,
      picture.right - padX,
      picture.bottom - padY,
    );
    final base = scaleFor(picture.size);
    final floor = math.max(base * 0.9, _minScale);
    // Le réglage de taille du texte du système agrandit tout l'écran tant
    // qu'il y a la place, plutôt que le texte seul, qui sortirait de ses
    // blocs.
    final start = base * textScale.clamp(1.0, _maxTextScale);

    final bandPad = (window.height * 0.045).clamp(12.0, 48.0);
    final band = window.height - picture.bottom;
    final hasBand =
        band >= PauseInfoMetrics.footerHeight(start) + bandPad + 12 * start;
    final bandFooterBottom = window.height - bandPad;

    final attempts = <(_Plan, bool)>[
      (_plans[0], false),
      (_plans[1], false),
      if (hasBand) (_plans[0], true),
      if (hasBand) (_plans[1], true),
      for (final plan in _plans.skip(2)) (plan, hasBand),
    ];
    for (final (plan, inBand) in attempts) {
      for (var scale = start; scale > floor - 0.005; scale -= 0.01) {
        final layout = _place(
          plan,
          blocks: blocks,
          picture: picture,
          inner: inner,
          scale: scale,
          footerBottom: inBand ? bandFooterBottom : inner.bottom,
          inBand: inBand,
        );
        if (layout != null) return layout;
      }
    }
    // Rien ne tient, pas même la barre : le voile reste seul.
    return PauseInfoLayout._(
      scale: floor,
      slots: const [],
      body: null,
      clock: null,
      status: null,
      statusLines: 0,
      next: null,
      footer: null,
      footerInBand: false,
      showHint: false,
    );
  }

  /// Le facteur entre les tailles d'[AppType] et ce qui se dessine. 1 sur une
  /// image de 1280 de large.
  final double scale;

  /// La fiche, de haut en bas : seulement les blocs qui tiennent.
  final List<PauseInfoSlot> slots;

  /// La colonne de la fiche, dont le bas est celui de la carte de l'épisode
  /// suivant. Null quand l'image ne porte aucun bloc.
  final Rect? body;

  /// L'heure : l'encre de ses chiffres, pas leurs boîtes ([PauseClock]). Null
  /// quand elle s'efface.
  final Rect? clock;

  /// Le corps de ses chiffres.
  double get clockSize => (clock?.height ?? 0.0) / PauseClock.heightFor(1);

  /// « En pause », la date et la fin, en haut à droite.
  final Rect? status;
  final int statusLines;

  /// La carte de l'épisode suivant, en bas à droite.
  final Rect? next;

  /// La barre du temps et ce qui reste.
  final Rect? footer;

  /// La barre a quitté l'image, trop fine, pour la bande noire du bas.
  final bool footerInBand;

  /// La touche qui reprend a sa place à côté du temps restant.
  final bool showHint;

  static const double _minScale = 0.8;
  static const double _maxTextScale = 1.3;

  /// L'échelle des tailles pour une image de [picture].
  ///
  /// Mesurée sur 540 de haut et non 720 : un film large sur un téléviseur
  /// n'en fait que 535 sur 1280, et ses textes ne doivent pas rapetisser
  /// parce qu'il a des bandes. Au-dessus de 1, l'écran grandit moins vite que
  /// l'image : un moniteur se regarde de plus près qu'un téléviseur.
  static double scaleFor(Size picture) {
    final raw = math.min(picture.width / 1280, picture.height / 540);
    if (raw >= 1) return math.min(1 + (raw - 1) * 0.65, 2.2);
    return math.max(raw, 0.85);
  }

  /// Du plus riche au plus sobre. Le premier qui tient est le bon.
  static const List<_Plan> _plans = [
    _Plan(titleLines: 2, overviewLines: 4),
    _Plan(),
    _Plan(extras: false),
    _Plan(extras: false, overviewLines: 2),
    _Plan(extras: false, overviewLines: 0),
    _Plan(extras: false, overviewLines: 0, meta: false),
    _Plan(extras: false, overviewLines: 0, meta: false, clock: _smallClock),
    _Plan(
      extras: false,
      overviewLines: 0,
      meta: false,
      clock: _smallClock,
      episodeLine: false,
    ),
    _Plan(
      extras: false,
      overviewLines: 0,
      meta: false,
      clock: _smallClock,
      episodeLine: false,
      titleLines: 0,
    ),
    _Plan(
      extras: false,
      overviewLines: 0,
      meta: false,
      clock: 0,
      episodeLine: false,
      titleLines: 0,
    ),
    _Plan(
      extras: false,
      overviewLines: 0,
      meta: false,
      clock: 0,
      episodeLine: false,
      titleLines: 0,
      mark: false,
    ),
  ];

  static const double _smallClock = 0.15;

  static PauseInfoLayout? _place(
    _Plan plan, {
    required PauseInfoBlocks blocks,
    required Rect picture,
    required Rect inner,
    required double scale,
    required double footerBottom,
    required bool inBand,
  }) {
    final footer = Rect.fromLTRB(
      inner.left,
      footerBottom - PauseInfoMetrics.footerHeight(scale),
      inner.right,
      footerBottom,
    );
    final bottom = inBand
        ? inner.bottom
        : footer.top - PauseInfoMetrics.footerGap * scale;
    final height = bottom - inner.top;
    if (height <= 0 || inner.width <= 0) return null;

    final statusLines = _statusLines(inner.width, height, blocks, scale);
    final statusWidth = _statusWidth(statusLines) * scale;
    final statusHeight = PauseInfoMetrics.statusHeight(statusLines, scale);
    final nextHeight = PauseInfoMetrics.nextHeight(scale);
    final hasNext = blocks.next &&
        inner.width >=
            (PauseInfoMetrics.nextWidth +
                    PauseInfoMetrics.columnGap +
                    PauseInfoMetrics.columnMinWidth) *
                scale &&
        height >=
            statusHeight + PauseInfoMetrics.cornerGap * scale + nextHeight;
    final right = math.max(
      statusWidth,
      hasNext ? PauseInfoMetrics.nextWidth * scale : 0.0,
    );
    // Ce que « En pause » et l'épisode suivant laissent à gauche d'eux.
    final free = inner.width -
        right -
        (right > 0 ? PauseInfoMetrics.columnGap * scale : 0.0);
    final column = math.min(PauseInfoMetrics.columnWidth * scale, free);
    if (column <= 0) return null;

    final pieces = _pieces(plan, blocks, scale);
    final total =
        pieces.fold<double>(0, (sum, piece) => sum + piece.gap + piece.height);
    final clockGap = pieces.isEmpty ? 0.0 : PauseInfoMetrics.clockGap * scale;
    final clockRoom = plan.clock > 0
        ? PauseInfoMetrics.clockRoom(picture.height * plan.clock, column) +
            clockGap
        : 0.0;
    // Un demi-point de marge : les sommes de fractions ne tombent pas juste.
    if (clockRoom + total > height - 0.5) return null;

    final slots = <PauseInfoSlot>[];
    var top = bottom - total;
    for (final piece in pieces) {
      top += piece.gap;
      slots.add(PauseInfoSlot(
        block: piece.block,
        rect: Rect.fromLTWH(inner.left, top, column, piece.height),
        gap: piece.gap,
        lines: piece.lines,
      ));
      top += piece.height;
    }
    final clock = plan.clock > 0
        ? _clockIn(
            picture,
            inner: inner,
            width: free,
            floor: bottom - total - clockGap,
          )
        : null;
    return PauseInfoLayout._(
      scale: scale,
      slots: slots,
      body: slots.isEmpty
          ? null
          : Rect.fromLTRB(
              inner.left,
              math.max(inner.top, clock?.bottom ?? inner.top),
              inner.left + column,
              bottom,
            ),
      clock: clock,
      status: statusLines == 0
          ? null
          : Rect.fromLTWH(
              inner.right - statusWidth, inner.top, statusWidth, statusHeight),
      statusLines: statusLines,
      next: !hasNext
          ? null
          : Rect.fromLTRB(
              inner.right - PauseInfoMetrics.nextWidth * scale,
              bottom - nextHeight,
              inner.right,
              bottom,
            ),
      footer: footer,
      footerInBand: inBand,
      showHint: inner.width >= PauseInfoMetrics.hintMinWidth * scale,
    );
  }

  /// L'heure dans son cadre : la plus grande qui y tienne sans passer les
  /// marges du texte ([inner]), contre celle de gauche et centrée en hauteur.
  /// [width] est ce que ses voisins de droite lui laissent, [floor] le haut de
  /// la fiche avec toutes ses lignes, moins le jour : une fiche qui monte dans
  /// le cadre la pousse vers le haut, puis la rapetisse.
  static Rect _clockIn(
    Rect picture, {
    required Rect inner,
    required double width,
    required double floor,
  }) {
    final frameTop = picture.top + picture.height * PauseInfoMetrics.clockTop;
    final frameBottom =
        picture.top + picture.height * PauseInfoMetrics.clockBottom;
    final right = math.min(
      picture.left + picture.width * PauseInfoMetrics.clockRight,
      inner.left + width,
    );
    final top = math.max(frameTop, inner.top);
    final bottom = math.min(frameBottom, floor);
    final size = math.min(
      (right - inner.left) / PauseClock.widthFor(1),
      (bottom - top) / PauseClock.heightFor(1),
    );
    final height = PauseClock.heightFor(size);
    final centered = (frameTop + frameBottom - height) / 2;
    return Rect.fromLTWH(
      inner.left,
      // Pas `clamp` : un arrondi qui inverse ses bornes y est une erreur.
      math.max(top, math.min(centered, bottom - height)),
      PauseClock.widthFor(size),
      height,
    );
  }

  /// Ce qui tient en haut à droite : les trois lignes, « En pause » seul, ou
  /// rien. La fiche et lui ne partagent jamais la même colonne, donc ne se
  /// croisent pas, quelle que soit la hauteur de la fiche.
  static int _statusLines(
    double width,
    double height,
    PauseInfoBlocks blocks,
    double scale,
  ) {
    final full = blocks.endClock ? 3 : 2;
    for (final lines in [full, 1]) {
      final column =
          width - (_statusWidth(lines) + PauseInfoMetrics.columnGap) * scale;
      final minColumn = lines == 1
          ? PauseInfoMetrics.columnMinWidth * 0.5
          : PauseInfoMetrics.columnMinWidth;
      if (column >= minColumn * scale &&
          height >= PauseInfoMetrics.statusHeight(lines, scale)) {
        return lines;
      }
    }
    return 0;
  }

  static double _statusWidth(int lines) => switch (lines) {
        0 => 0,
        1 => PauseInfoMetrics.statusShortWidth,
        _ => PauseInfoMetrics.statusWidth,
      };

  static List<_Piece> _pieces(
    _Plan plan,
    PauseInfoBlocks blocks,
    double scale,
  ) {
    final pieces = <_Piece>[];
    void add(PauseInfoBlock block, double height, {int lines = 1}) {
      pieces.add(_Piece(
        block: block,
        height: height,
        gap: pieces.isEmpty ? 0 : PauseInfoMetrics.gapAbove(block) * scale,
        lines: lines,
      ));
    }

    if (blocks.mark && plan.mark) {
      add(
        PauseInfoBlock.mark,
        math.max(
          PauseInfoMetrics.markHeight * scale,
          PauseInfoText.markName.lineHeight(scale) * 2,
        ),
      );
    }
    if (blocks.episodeLine && plan.episodeLine) {
      add(PauseInfoBlock.episodeLine, PauseInfoText.eyebrow.lineHeight(scale));
    }
    if (blocks.title && plan.titleLines > 0) {
      add(
        PauseInfoBlock.title,
        PauseInfoText.title.lineHeight(scale) * plan.titleLines,
        lines: plan.titleLines,
      );
    }
    if (blocks.meta && plan.meta) {
      add(PauseInfoBlock.meta, PauseInfoText.line.lineHeight(scale));
    }
    if (blocks.tagline && plan.extras) {
      add(PauseInfoBlock.tagline, PauseInfoText.tagline.lineHeight(scale));
    }
    if (blocks.overview && plan.overviewLines > 0) {
      add(
        PauseInfoBlock.overview,
        PauseInfoText.overview.lineHeight(scale) * plan.overviewLines,
        lines: plan.overviewLines,
      );
    }
    if (blocks.credits > 0 && plan.extras) {
      add(
        PauseInfoBlock.credits,
        PauseInfoText.line.lineHeight(scale) * blocks.credits +
            PauseInfoMetrics.creditGap * scale * (blocks.credits - 1),
        lines: blocks.credits,
      );
    }
    return pieces;
  }
}

/// Ce que la fiche garde : voir [PauseInfoLayout._plans].
class _Plan {
  const _Plan({
    this.clock = 0.2,
    this.mark = true,
    this.episodeLine = true,
    this.titleLines = 1,
    this.meta = true,
    this.extras = true,
    this.overviewLines = 3,
  });

  /// La part de l'image gardée pour l'heure ([PauseInfoMetrics.clockRoom]).
  /// 0 : pas d'heure.
  final double clock;
  final bool mark;
  final bool episodeLine;
  final int titleLines;
  final bool meta;

  /// L'accroche et le générique d'un film.
  final bool extras;
  final int overviewLines;
}

/// Un bloc mesuré, avant d'être posé.
class _Piece {
  const _Piece({
    required this.block,
    required this.height,
    required this.gap,
    required this.lines,
  });

  final PauseInfoBlock block;
  final double height;
  final double gap;
  final int lines;
}
