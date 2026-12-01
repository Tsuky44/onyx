import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_type.dart';
import 'onyx/onyx_chrome_theme.dart';

/// La géométrie de la page de l'épisode suivant, « face à face » : la vignette
/// de l'épisode qui finit et l'image de celui qui vient, le texte, les boutons,
/// le logo et Retour.
///
/// Une seule source pour la page, qui perce son fond à la place de la vignette,
/// pour l'image qui s'y range (`PlayerVideoStage`) et pour le tap qui veut dire
/// « plus tard » : trois calculs séparés, et l'image ne tombe plus dans son
/// trou.
///
/// Deux formats, aux cotes des maquettes retenues, mises à l'échelle de
/// l'écran :
/// - **large** (16:9 et plus) : à gauche la vignette et le texte dessous, à
///   droite la grande image et les boutons dessous ;
/// - **haut** (5:4, 4:3, et 16:10 quand le texte manque de place) : les deux
///   images en haut, alignées par le bas, puis le texte et les boutons sur
///   toute la largeur.
///
/// Pur, en unités de mise en page : sur un téléviseur, celles de
/// `PlayerTvScale` (1280 de large), que [videoAt] ramène à l'écran. Voir
/// `docs/adr/2026-12-01-fytroz-episode-suivant-plein-cadre.md`.
@immutable
class NextEpisodeLayout {
  const NextEpisodeLayout._({
    required this.size,
    required this.tall,
    required this.scale,
    required this.backButton,
    required this.logo,
    required this.video,
    required this.videoLabel,
    required this.image,
    required this.text,
    required this.play,
    required this.later,
  });

  /// [insets] : l'encoche et la barre de gestes. [chrome] : les tailles du
  /// lecteur sur cet écran, d'où viennent la place et la taille du logo.
  /// [backButton] : faux sur un téléviseur, où Retour est une touche.
  /// [windowInset] : ce que les feux de la fenêtre prennent en haut sur Mac.
  factory NextEpisodeLayout(
    Size size, {
    EdgeInsets insets = EdgeInsets.zero,
    TextScaler textScaler = TextScaler.noScaling,
    OnyxChromeMetrics chrome = const OnyxChromeMetrics.wide(),
    bool backButton = true,
    double windowInset = 0,
  }) {
    final head = _Head.of(
      size,
      insets: insets,
      chrome: chrome,
      backButton: backButton,
      windowInset: windowInset,
    );
    final aspect = size.height > 0 ? size.width / size.height : 1.0;
    if (aspect < _tallBelow) return _tall(size, insets, textScaler, head);
    final wide = _wide(size, insets, head);
    if (aspect >= _wideFrom) return wide;
    // Entre les deux (16:10, 3:2), la colonne de gauche doit porter le titre
    // sur deux lignes et deux lignes de résumé.
    return wide.text.height >= wide._textNeed(textScaler, titleLines: 2)
        ? wide
        : _tall(size, insets, textScaler, head);
  }

  final Size size;

  /// Le format haut : les deux images en haut, le texte et les boutons dessous.
  final bool tall;

  /// La taille de l'écran rapportée à celle de la maquette du format.
  final double scale;

  /// Retour, là où le lecteur le met. Nul sur un téléviseur.
  final Rect? backButton;

  /// Le logo de la série, à la place et à la taille du lecteur.
  final Rect logo;

  /// La vignette de l'épisode qui finit.
  final Rect video;

  /// Son libellé, au-dessus d'elle. Nul au format large : il est écrit à son
  /// pied.
  final Rect? videoLabel;

  /// L'image de l'épisode qui vient.
  final Rect image;

  /// Le texte. Calé en haut au format large, en bas au format haut.
  final Rect text;

  final Rect play;
  final Rect later;

  // --- Cotes des maquettes -------------------------------------------------

  /// Les deux images sont en 16:9, quelle que soit la forme de la fenêtre.
  static const double pictureAspect = 16 / 9;

  /// À partir de ce rapport, toujours le format large ; sous l'autre, toujours
  /// le format haut.
  static const double _wideFrom = 1.7;
  static const double _tallBelow = 1.5;

  static const Size _wideModel = Size(1280, 720);
  static const Size _tallModel = Size(1200, 970);

  /// La vignette rapportée à la grande image, dans chaque maquette.
  static const double _wideRatio = 420 / 708;
  static const double _tallRatio = 400 / 664;

  /// Au format haut, la vignette prend ce que la grande image laisse, sans
  /// jamais lui disputer la page.
  static const double _tallRatioMax = 0.72;

  /// Ce qu'un doigt demande : un écran de 390 de haut réduirait les boutons à
  /// 45.
  static const double _minButton = 48;

  /// L'interligne des textes, dit ici parce que leur place se calcule avec.
  static const double labelLine = 1.3;
  double get titleLine => tall ? 1.02 : 1.04;
  double get overviewLine => tall ? 1.55 : 1.5;

  double get labelSize =>
      math.max(AppType.caption, (tall ? 16 : 15) * scale);
  double get titleSize =>
      math.max(AppType.title2, (tall ? 72 : 50) * scale);
  double get overviewSize =>
      math.max(AppType.subhead, (tall ? 19 : 17) * scale);

  /// Entre deux blocs de texte.
  double get textGap => math.max(6, (tall ? 14 : 12) * scale);

  /// Au-delà, une ligne de résumé ne se suit plus de l'œil.
  double get overviewWidth =>
      tall ? math.min(text.width, math.max(320, 900 * scale)) : text.width;

  double get playLabelSize =>
      math.max(AppType.headline, (tall ? 26 : 24) * scale);
  double get laterLabelSize =>
      math.max(AppType.callout, (tall ? 22 : 20) * scale);

  double get videoRadius => math.max(10, 16 * scale);
  double get imageRadius => math.max(12, 20 * scale);

  /// Le disque de lecture, au milieu de la grande image.
  double get discSize =>
      math.min(math.max(64, 120 * scale), image.height * 0.5);

  /// Un téléphone couché : le résumé s'y efface avant que le titre ne
  /// rapetisse.
  bool get compact => size.height < 480;

  /// [video] en pixels de l'écran, dont une unité de mise en page vaut [unit]
  /// (`PlayerTvScale.factorFor`, 1 hors téléviseur).
  Rect videoAt(double unit) => Rect.fromLTRB(
        video.left * unit,
        video.top * unit,
        video.right * unit,
        video.bottom * unit,
      );

  /// La hauteur du texte avec un titre de [titleLines] lignes et deux lignes
  /// de résumé.
  double _textNeed(TextScaler scaler, {required int titleLines}) =>
      scaler.scale(labelSize) * labelLine +
      textGap +
      scaler.scale(titleSize) * titleLine * titleLines +
      textGap +
      scaler.scale(overviewSize) * overviewLine * 2;

  // --- Format large --------------------------------------------------------

  static NextEpisodeLayout _wide(Size size, EdgeInsets insets, _Head head) {
    final s = math.min(
      size.width / _wideModel.width,
      size.height / _wideModel.height,
    );
    final area = _area(size, insets, head, side: 56 * s, top: 124 * s, bottom: 44 * s, scale: s);
    final gap = 40 * s;
    final button = math.max(_minButton, 84 * s);
    final between = math.max(12.0, 24 * s);
    // La largeur commande en 16:9, la hauteur au-delà : un écran 21:9 ou 32:9
    // garde une page de la même forme, centrée, au lieu d'une image qui en
    // chasserait les boutons.
    final width = math.max(
      0.0,
      math.min(
        (area.width - gap) / (1 + _wideRatio),
        (area.height - button - between) * pictureAspect,
      ),
    );
    final videoWidth = width * _wideRatio;
    final left = area.left + (area.width - videoWidth - gap - width) / 2;
    final height = width / pictureAspect;
    // Un écran plus haut que la maquette (16:10) : l'air en trop va au-dessus
    // et en dessous, plutôt qu'entre l'image et ses boutons.
    final free = math.max(0.0, area.height - height - button);
    final shift = math.max(0.0, free - 96 * s) / 2;
    final top = area.top + shift;
    final bottom = area.bottom - shift;
    final video = Rect.fromLTWH(left, top, videoWidth, videoWidth / pictureAspect);
    final image = Rect.fromLTWH(video.right + gap, top, width, height);
    final textTop = video.bottom + math.max(10.0, 22 * s);
    final (play, later) = _buttons(
      Rect.fromLTRB(image.left, bottom - button, image.right, bottom),
      16 * s,
    );
    return NextEpisodeLayout._(
      size: size,
      tall: false,
      scale: s,
      backButton: head.back,
      logo: head.logo,
      video: video,
      videoLabel: null,
      image: image,
      text: Rect.fromLTRB(
          video.left, textTop, video.right, math.max(textTop, bottom)),
      play: play,
      later: later,
    );
  }

  // --- Format haut ---------------------------------------------------------

  static NextEpisodeLayout _tall(
    Size size,
    EdgeInsets insets,
    TextScaler scaler,
    _Head head,
  ) {
    final s = math.min(
      size.width / _tallModel.width,
      size.height / _tallModel.height,
    );
    final area = _area(size, insets, head, side: 56 * s, top: 160 * s, bottom: 56 * s, scale: s);
    final gap = 24 * s;
    final button = math.max(_minButton, 88 * s);
    final overButtons = math.max(12.0, 30 * s);
    final underImages = math.max(12.0, 24 * s);

    NextEpisodeLayout at(double width) {
      final height = width / pictureAspect;
      final videoWidth = math.max(
        0.0,
        math.min(area.width - gap - width, width * _tallRatioMax),
      );
      final row = area.top + height;
      final video = Rect.fromLTWH(
        area.left,
        row - videoWidth / pictureAspect,
        videoWidth,
        videoWidth / pictureAspect,
      );
      final labelHeight =
          scaler.scale(math.max(AppType.caption, 16 * s)) * labelLine;
      final textTop = row + underImages;
      final textBottom = area.bottom - button - overButtons;
      final (play, later) = _buttons(
        Rect.fromLTRB(area.left, area.bottom - button, area.right, area.bottom),
        16 * s,
      );
      return NextEpisodeLayout._(
        size: size,
        tall: true,
        scale: s,
        backButton: head.back,
        logo: head.logo,
        video: video,
        videoLabel: Rect.fromLTWH(
          video.left,
          video.top - math.max(6, 14 * s) - labelHeight,
          videoWidth,
          labelHeight,
        ),
        image: Rect.fromLTWH(area.right - width, area.top, width, height),
        text: Rect.fromLTRB(
            area.left, textTop, area.right, math.max(textTop, textBottom)),
        play: play,
        later: later,
      );
    }

    final widest = math.max(0.0, (area.width - gap) / (1 + _tallRatio));
    final full = at(widest);
    // Le titre et deux lignes de résumé ont leur place avant que l'image n'ait
    // toute la sienne. Pas en dessous de la moitié : avec un texte système
    // très agrandi, c'est le texte qui se réduit (`NextEpisodeTextFit`).
    final missing =
        full._textNeed(scaler, titleLines: 1) - full.text.height;
    if (missing <= 0) return full;
    return at(math.max(widest / 2, widest - missing * pictureAspect));
  }

  // --- Commun --------------------------------------------------------------

  static Rect _area(
    Size size,
    EdgeInsets insets,
    _Head head, {
    required double side,
    required double top,
    required double bottom,
    required double scale,
  }) {
    final left = insets.left + side;
    // Sous le logo, même quand les feux d'un Mac le descendent.
    final from = math.max(insets.top + top, head.bottom + math.max(8, 16 * scale));
    return Rect.fromLTRB(
      left,
      from,
      math.max(left, size.width - insets.right - side),
      math.max(from, size.height - insets.bottom - bottom),
    );
  }

  /// « Lire » aux deux tiers, « Plus tard » au tiers.
  static (Rect, Rect) _buttons(Rect row, double gap) {
    final third = math.max(0.0, (row.width - gap) / 3);
    return (
      Rect.fromLTWH(row.left, row.top, third * 2, row.height),
      Rect.fromLTWH(row.right - third, row.top, third, row.height),
    );
  }
}

/// Le haut de la page : Retour et le logo, là où le lecteur les met, sans ce
/// qu'il a à droite.
@immutable
class _Head {
  const _Head({required this.back, required this.logo, required this.bottom});

  factory _Head.of(
    Size size, {
    required EdgeInsets insets,
    required OnyxChromeMetrics chrome,
    required bool backButton,
    required double windowInset,
  }) {
    final top = insets.top + windowInset + chrome.topInset;
    final height = backButton
        ? math.max(chrome.logoHeight, chrome.hitSize)
        : chrome.logoHeight;
    final left = insets.left + chrome.gutter;
    final logoLeft = backButton ? left + chrome.hitSize + _backGap : left;
    final right = math.max(
      logoLeft,
      math.min(size.width - insets.right - chrome.gutter,
          logoLeft + size.width * 0.5),
    );
    return _Head(
      back: backButton
          ? Rect.fromCenter(
              center: Offset(left + chrome.hitSize / 2, top + height / 2),
              width: _backSize,
              height: _backSize,
            )
          : null,
      logo: Rect.fromLTWH(
        logoLeft,
        top + (height - chrome.logoHeight) / 2,
        right - logoLeft,
        chrome.logoHeight,
      ),
      bottom: top + height,
    );
  }

  /// Le disque de `PlayerBackButton`, et ce qui le sépare du logo dans le
  /// chrome du lecteur.
  static const double _backSize = 40;
  static const double _backGap = 8;

  final Rect? back;
  final Rect logo;
  final double bottom;
}

/// Ce que le bloc de texte montre dans la place qu'il a : la taille du titre,
/// ses lignes, et celles du résumé.
///
/// Le titre tient sur deux lignes au plus. Trop long, il rapetisse ; le résumé
/// est coupé à ce qui reste, et disparaît avant que quoi que ce soit ne
/// déborde. Pur : la mesure du texte est donnée.
@immutable
class NextEpisodeTextFit {
  const NextEpisodeTextFit({
    required this.titleSize,
    required this.titleLines,
    required this.overviewLines,
  });

  /// [label], [gap] et [overviewLine] sont des hauteurs ; [overviewLines] ce
  /// que le résumé prendrait entier, 0 sans résumé. [linesAt] et [lineAt]
  /// disent les lignes du titre et leur hauteur à une taille donnée.
  ///
  /// [keepOverview] : le titre rapetisse pour garder deux lignes de résumé.
  /// Faux sur un téléphone couché, où le résumé s'efface le premier.
  factory NextEpisodeTextFit.of({
    required double height,
    required double titleSize,
    required double label,
    required double gap,
    required double overviewLine,
    required int overviewLines,
    required int Function(double size) linesAt,
    required double Function(double size) lineAt,
    bool keepOverview = true,
  }) {
    double used(double size, int lines) => label + gap + lineAt(size) * lines;
    int room(double size, int lines) {
      if (overviewLines <= 0 || overviewLine <= 0) return 0;
      final left = height + _slack - used(size, lines) - gap;
      final fits = (left / overviewLine).floor();
      return math.max(0, math.min(fits, overviewLines));
    }

    NextEpisodeTextFit fit(double size, int lines) => NextEpisodeTextFit(
          titleSize: size,
          titleLines: lines,
          overviewLines: room(size, lines),
        );

    final wanted = keepOverview ? math.min(2, overviewLines) : 0;
    for (final least in {wanted, 0}) {
      for (final step in _steps) {
        final size = titleSize * step;
        final lines = math.max(1, linesAt(size));
        if (lines > 2 || used(size, lines) > height + _slack) continue;
        if (room(size, lines) < least) continue;
        return fit(size, lines);
      }
    }
    // Trop long même réduit, ou sans la place : coupé, à la plus grande taille
    // qui tienne sur deux lignes, sinon sur une. Pas plus petit pour autant :
    // un titre de dix points coupé ne dit rien de plus.
    for (final most in const [2, 1]) {
      for (final step in _cutSteps) {
        final size = titleSize * step;
        final lines = math.min(most, math.max(1, linesAt(size)));
        if (used(size, lines) <= height + _slack) return fit(size, lines);
      }
    }
    return fit(titleSize * _cutSteps.last, 1);
  }

  /// L'arrondi de mise en page.
  static const double _slack = 0.5;

  static const List<double> _steps = [1, 0.92, 0.84, 0.76, 0.68];
  static const List<double> _cutSteps = [0.68, 0.6, 0.52, 0.45];

  final double titleSize;
  final int titleLines;
  final int overviewLines;
}
