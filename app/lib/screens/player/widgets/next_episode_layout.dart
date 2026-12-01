import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_type.dart';

/// La géométrie de la page de l'épisode suivant : le bloc de texte en bas à
/// gauche, et la vignette de l'épisode qui finit.
///
/// Une seule source pour la page, qui découpe son fond à la place de la
/// vignette, pour l'image qui s'y range (`PlayerVideoStage`) et pour le tap
/// qui veut dire « plus tard » : trois calculs séparés, et l'image ne tombe
/// plus dans son trou.
///
/// Pur, en unités de mise en page : sur un téléviseur, celles de
/// `PlayerTvScale` (1280 de large), que [videoFrameAt] ramène à l'écran. Voir
/// `docs/adr/2026-12-01-fytroz-episode-suivant-plein-cadre.md`.
@immutable
class NextEpisodeLayout {
  const NextEpisodeLayout(
    this.size, {
    this.insets = EdgeInsets.zero,
    this.textScaler = TextScaler.noScaling,
  });

  NextEpisodeLayout.of(BuildContext context, this.size)
      : insets = MediaQuery.paddingOf(context),
        textScaler = MediaQuery.textScalerOf(context);

  final Size size;

  /// L'encoche et la barre de gestes d'un téléphone.
  final EdgeInsets insets;

  /// La taille de texte du système : un bloc plus haut laisse moins de place
  /// à la vignette.
  final TextScaler textScaler;

  // --- La vignette --------------------------------------------------------
  //
  // Tout ce qui la place est ici : la déplacer ou l'agrandir, c'est changer
  // ces valeurs, rien d'autre.

  /// Toujours 16:9, quelle que soit la forme de la fenêtre. Elle prenait celle
  /// de la fenêtre : presque carrée en 5:4, avec les bandes noires de l'image
  /// dedans.
  static const double videoAspect = 16 / 9;

  /// Le coin où elle se range.
  static const Alignment videoAnchor = Alignment.topRight;

  /// Sa largeur, en part de celle de l'écran.
  static const double videoWidthShare = 0.33;

  /// Ce qu'elle ne dépasse pas en hauteur, en part de celle de l'écran : en
  /// 21:9 et au-delà, un tiers de la largeur en ferait plus de la moitié.
  static const double videoHeightShare = 0.42;

  /// Dans une fenêtre étroite, une part de la largeur ne suffit plus à lire un
  /// générique.
  static const double _videoMinWidth = 240;

  /// En dessous, elle ne rétrécit plus, quitte à toucher le texte : seulement
  /// dans une fenêtre trop petite pour porter la page.
  static const double _videoFloorWidth = 120;

  /// L'écart au bord de l'écran, hors encoche : 64 et 56 sur 1280.
  EdgeInsets get _videoMargins {
    if (compact) {
      return const EdgeInsets.symmetric(horizontal: 24, vertical: 12);
    }
    final side = size.width >= 1280
        ? size.width * 0.05
        : math.max(24.0, 64 - (1280 - size.width) * 0.1);
    // Sous 48, la barre de titre d'une fenêtre (28) la toucherait.
    final top = math.max(48.0, side * 0.875);
    return EdgeInsets.symmetric(horizontal: side, vertical: top);
  }

  /// Où tombe la vignette : 16:9, dans l'écran, jamais sur le bloc de texte.
  Rect get videoFrame {
    final area = (insets + _videoMargins).deflateRect(Offset.zero & size);
    final wanted = [
      math.max(size.width * videoWidthShare, _videoMinWidth),
      size.height * videoHeightShare * videoAspect,
      math.max(0.0, area.width),
      math.max(0.0, area.height * videoAspect),
    ].reduce(math.min);

    Rect at(double width) =>
        videoAnchor.inscribe(Size(width, width / videoAspect), area);

    final text = textBlock.inflate(compact ? 12 : 16);
    if (!at(wanted).overlaps(text)) return at(wanted);
    // La plus large qui ne touche pas le texte : à côté du bloc ou au-dessus,
    // selon ce que la forme de l'écran laisse. Elle grandit depuis son coin,
    // donc la question se tranche par moitiés, quel que soit ce coin.
    var low = math.min(_videoFloorWidth, wanted);
    var high = wanted;
    for (var i = 0; i < 24; i++) {
      final middle = (low + high) / 2;
      if (at(middle).overlaps(text)) {
        high = middle;
      } else {
        low = middle;
      }
    }
    return at(low);
  }

  /// [videoFrame] en pixels de l'écran, dont une unité de mise en page vaut
  /// [unit] (`PlayerTvScale.factorFor`, 1 hors téléviseur).
  Rect videoFrameAt(double unit) {
    final frame = videoFrame;
    return Rect.fromLTRB(
      frame.left * unit,
      frame.top * unit,
      frame.right * unit,
      frame.bottom * unit,
    );
  }

  // --- Le bloc de texte ---------------------------------------------------

  /// Un téléphone couché : mêmes blocs, à la taille d'un doigt et d'un écran
  /// de 390 de haut, au lieu de la page réduite d'un bloc qui rendait le texte
  /// illisible.
  bool get compact => size.height < 480;

  double get textLeft => (compact ? 24.0 : 80.0) + insets.left;
  double get textBottom => (compact ? 20.0 : 72.0) + insets.bottom;
  double get textWidth => math.min(620.0, size.width * 0.62);

  /// La hauteur d'une ligne sans interligne imposé, en part de sa taille :
  /// celle de Manrope (1,366), arrondie au-dessus.
  static const double _naturalLine = 1.37;

  /// La hauteur des boutons, que la taille de texte du système ne change pas.
  static const double _buttons = 48;

  /// La place que le bloc de texte peut prendre, tous ses blocs présents : un
  /// titre sur deux lignes et un résumé plein. La vignette s'en écarte même
  /// quand le titre est court : sa taille ne dépend pas de l'épisode.
  Rect get textBlock {
    double text(double fontSize, {double height = _naturalLine, int lines = 1}) =>
        textScaler.scale(fontSize) * height * lines;
    final height = compact
        ? text(AppType.footnote) +
            4 +
            text(AppType.display, height: 1.06, lines: 2) +
            6 +
            text(AppType.body) +
            8 +
            text(AppType.body, height: 1.5, lines: 2) +
            14 +
            _buttons
        : text(AppType.body) +
            10 +
            text(AppType.stageTitle, height: 1.06, lines: 2) +
            14 +
            text(AppType.headline) +
            16 +
            text(AppType.headline, height: 1.5, lines: 3) +
            28 +
            _buttons;
    return Rect.fromLTWH(
      textLeft,
      size.height - textBottom - height,
      textWidth,
      height,
    );
  }
}
