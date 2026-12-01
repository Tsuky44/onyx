import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'next_episode_sizes.dart';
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
/// Deux formats, aux cotes des maquettes retenues. Les images et les marges
/// suivent l'écran ; ce qui se lit et ce qui se presse a ses tailles à lui
/// ([NextEpisodeSizes]) :
/// - **large** (16:9 et plus) : à gauche la vignette et le texte dessous, à
///   droite la grande image et les boutons dessous ;
/// - **haut** (5:4, 4:3, et 16:10 quand le texte manque de place) : les deux
///   images en haut, alignées par le bas, puis le texte et les boutons, calés
///   sur les deux colonnes des images.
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
    required this.sizes,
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
  /// lecteur sur cet écran, d'où vient la place du logo et de Retour.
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
    return wide.text.height >=
            wide.sizes.textHeight(textScaler, titleLines: 2)
        ? wide
        : _tall(size, insets, textScaler, head);
  }

  final Size size;

  /// Le format haut : les deux images en haut, le texte et les boutons dessous.
  final bool tall;

  /// La taille de l'écran rapportée à celle de la maquette du format : celle
  /// des images et des marges, pas celle des textes.
  final double scale;

  /// Les tailles des textes, des boutons et du disque.
  final NextEpisodeSizes sizes;

  /// Retour, au bord où le lecteur le met, au milieu de la hauteur du logo.
  /// Nul sur un téléviseur.
  final Rect? backButton;

  /// Le logo de la série, en haut à gauche comme dans le lecteur, en plus
  /// grand : ici rien ne lui dispute la place.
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

  /// La place comptée aux boutons du format large dans la maquette. Les images
  /// s'arrêtent là même si les boutons sont plus petits : un écran 21:9 y
  /// gagnerait une image plus grande, et perdrait la forme de la page.
  static const double _wideButtonRoom = 84;

  /// Au format haut, « Lire » dit son compte à rebours : il ne descend pas à
  /// la largeur d'une vignette de fenêtre étroite.
  static const double _minPlayWidth = 240;

  /// La largeur du résumé.
  double get overviewWidth => math.min(text.width, sizes.overviewMeasure);

  double get videoRadius => math.max(10, 16 * scale);
  double get imageRadius => math.max(12, 20 * scale);

  /// Le disque de lecture, au milieu de la grande image.
  double get discSize => math.min(sizes.disc, image.height * 0.5);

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

  // --- Format large --------------------------------------------------------

  static NextEpisodeLayout _wide(Size size, EdgeInsets insets, _Head head) {
    final s = math.min(
      size.width / _wideModel.width,
      size.height / _wideModel.height,
    );
    final sizes = NextEpisodeSizes(s, tall: false);
    final area = _area(size, insets, head, side: 56 * s, top: 124 * s, bottom: 44 * s, scale: s);
    final gap = 40 * s;
    final button = sizes.button;
    final between = math.max(12.0, 24 * s);
    final room =
        math.max(NextEpisodeSizes.minButton, _wideButtonRoom * s) + between;
    // La largeur commande en 16:9, la hauteur au-delà : un écran 21:9 ou 32:9
    // garde une page de la même forme, centrée, au lieu d'une image qui en
    // chasserait les boutons.
    final width = math.max(
      0.0,
      math.min(
        (area.width - gap) / (1 + _wideRatio),
        (area.height - room) * pictureAspect,
      ),
    );
    final videoWidth = width * _wideRatio;
    final left = area.left + (area.width - videoWidth - gap - width) / 2;
    final height = width / pictureAspect;
    // L'air en trop (un écran plus haut que la maquette, ou des boutons qui
    // ne grandissent plus avec lui) va au-dessus et en dessous, plutôt
    // qu'entre l'image et ses boutons.
    final free = math.max(0.0, area.height - height - button);
    final air = math.max(between, 64 * sizes.scale);
    final shift = math.max(0.0, free - air) / 2;
    final top = area.top + shift;
    final bottom = area.bottom - shift;
    final video = Rect.fromLTWH(left, top, videoWidth, videoWidth / pictureAspect);
    final image = Rect.fromLTWH(video.right + gap, top, width, height);
    final textTop = video.bottom + math.max(10.0, 22 * s);
    // « Lire » et « Plus tard » ont ensemble la largeur de l'image.
    final buttonGap = 16 * s;
    final (play, later) = _buttons(
      Offset(image.left, bottom - button),
      play: math.max(0.0, (width - buttonGap) * 2 / 3),
      gap: buttonGap,
      height: button,
    );
    return NextEpisodeLayout._(
      size: size,
      tall: false,
      scale: s,
      sizes: sizes,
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
    final sizes = NextEpisodeSizes(s, tall: true);
    final area = _area(size, insets, head, side: 56 * s, top: 120 * s, bottom: 56 * s, scale: s);
    final gap = 24 * s;
    final button = sizes.button;
    final overButtons = math.max(12.0, 28 * sizes.scale);
    final underImages = math.max(12.0, 36 * sizes.scale);
    final labelHeight = NextEpisodeSizes.lineHeight(
        scaler, sizes.label, NextEpisodeSizes.labelLine);
    // Un titre sur deux lignes et deux lignes de résumé, ou une et quatre.
    final fullText = sizes.textHeight(scaler, titleLines: 2);

    NextEpisodeLayout at(double width) {
      final height = width / pictureAspect;
      final videoWidth = math.max(
        0.0,
        math.min(area.width - gap - width, width * _tallRatioMax),
      );
      // La page est un seul bloc, au milieu de la hauteur : une fenêtre
      // presque carrée laissait un trou entre les images et le texte, resté
      // en bas avec ses boutons.
      final room = math.max(0.0,
          area.height - height - underImages - overButtons - button);
      final shift = math.max(0.0, room - fullText) / 2;
      final row = area.top + shift + height;
      final bottom = area.bottom - shift;
      final video = Rect.fromLTWH(
        area.left,
        row - videoWidth / pictureAspect,
        videoWidth,
        videoWidth / pictureAspect,
      );
      final textTop = row + underImages;
      final textBottom = bottom - button - overButtons;
      // « Lire » a la largeur de la vignette, et « Plus tard » commence sous
      // l'image : sur toute la page, ils faisaient 1143 et 571 de large à
      // 1918 × 1550.
      final (play, later) = _buttons(
        Offset(area.left, bottom - button),
        play: math.max(
          videoWidth,
          math.max(
              0.0, math.min((area.width - gap) * 2 / 3, _minPlayWidth)),
        ),
        gap: gap,
        height: button,
      );
      return NextEpisodeLayout._(
        size: size,
        tall: true,
        scale: s,
        sizes: sizes,
        backButton: head.back,
        logo: head.logo,
        video: video,
        videoLabel: Rect.fromLTWH(
          video.left,
          video.top - math.max(6, 14 * sizes.scale) - labelHeight,
          videoWidth,
          labelHeight,
        ),
        image: Rect.fromLTWH(area.right - width, row - height, width, height),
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
        sizes.textHeight(scaler, titleLines: 1) - full.text.height;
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

  /// « Lire », de [play] de large, et « Plus tard », moitié moins.
  static (Rect, Rect) _buttons(
    Offset at, {
    required double play,
    required double gap,
    required double height,
  }) =>
      (
        Rect.fromLTWH(at.dx, at.dy, play, height),
        Rect.fromLTWH(at.dx + play + gap, at.dy, play / 2, height),
      );
}

/// Le haut de la page : Retour et le logo, au coin où le lecteur les met, sans
/// ce qu'il a à droite. Le logo est plus grand que le sien, et Retour à sa
/// mi-hauteur : c'est le seul endroit de la page qui nomme la série, et à la
/// taille fixe du lecteur (38) il s'y perdait dès que le reste grandissait.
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
    // Sur le petit côté : c'est lui qui dit si la fenêtre est grande, pas son
    // format. Comme les textes, il ne grossit plus guère dans une grande.
    final logoHeight = [
      _minLogo,
      chrome.logoHeight * _overChrome,
      _modelLogo *
          NextEpisodeSizes.readingScale(
              size.shortestSide / NextEpisodeLayout._wideModel.height),
    ].reduce(math.max);
    final height =
        backButton ? math.max(logoHeight, chrome.hitSize) : logoHeight;
    final left = insets.left + chrome.gutter;
    final logoLeft = backButton ? left + chrome.hitSize + _backGap : left;
    final right = math.max(
      logoLeft,
      math.min(
        size.width - insets.right - chrome.gutter,
        logoLeft +
            math.min(size.width * 0.5,
                math.max(_minLogoWidth, logoHeight * _logoAspect)),
      ),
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
        top + (height - logoHeight) / 2,
        right - logoLeft,
        logoHeight,
      ),
      bottom: top + height,
    );
  }

  /// Le disque de `PlayerBackButton`, et ce qui sépare sa cible du logo.
  static const double _backSize = 40;
  static const double _backGap = 14;

  /// La hauteur du logo dans une fenêtre de 720 ; jamais moins que [_minLogo],
  /// qui tient dans la rangée de Retour d'un téléphone, ni que le logo du
  /// lecteur agrandi d'un cinquième (un téléviseur : 72).
  static const double _modelLogo = 64;
  static const double _minLogo = 40;
  static const double _overChrome = 1.2;

  /// Un logo tout en longueur s'arrête là, au lieu de traverser la page ; le
  /// nom de la série, là où le logo manque, garde [_minLogoWidth] pour rester
  /// lisible.
  static const double _logoAspect = 5;
  static const double _minLogoWidth = 320;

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
