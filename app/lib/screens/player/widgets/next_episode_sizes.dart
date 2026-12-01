import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_type.dart';

/// Les tailles de lecture de la page de l'épisode suivant : les textes, les
/// boutons, le disque.
///
/// Elles ne suivent pas la fenêtre comme les images. Une image gagne à
/// grandir ; un texte se lit à la même distance dans une fenêtre de 1 500 de
/// haut et dans une de 700. Grossies comme la maquette, elles donnaient à
/// 1918 × 1550 un titre de 115 et des boutons de 141. Un téléviseur, lui, est
/// toujours mis en page sur 1280 (`PlayerTvScale`) : il a les tailles de la
/// maquette, vues de trois mètres. Voir
/// `docs/adr/2026-12-01-fytroz-episode-suivant-plein-cadre.md`.
@immutable
class NextEpisodeSizes {
  /// [pageScale] : la taille de l'écran rapportée à celle de la maquette.
  NextEpisodeSizes(double pageScale, {required this.tall})
      : scale = readingScale(pageScale);

  /// Le format haut, dont le titre a toute la largeur de la page.
  final bool tall;

  /// L'échelle de lecture ([readingScale]).
  final double scale;

  /// L'échelle de lecture d'une page à l'échelle [pageScale] : la même jusqu'à
  /// la maquette, pour que tout tienne dans une petite fenêtre ; au-delà,
  /// trois fois moins vite, et jamais plus que [maxScale].
  static double readingScale(double pageScale) => pageScale <= 1
      ? pageScale
      : math.min(maxScale, 1 + (pageScale - 1) / 3);

  static const double maxScale = 1.5;

  /// L'interligne des textes, dit ici parce que leur place se calcule avec.
  static const double labelLine = 1.3;
  static const double titleLine = 1.04;
  static const double overviewLine = 1.5;

  double get label => math.max(AppType.caption, 15 * scale);
  double get title => math.max(AppType.title2, (tall ? 58 : 50) * scale);
  double get overview => math.max(AppType.subhead, 18 * scale);

  /// Entre deux blocs de texte.
  double get gap => math.max(6, 12 * scale);

  /// Au-delà, une ligne de résumé ne se suit plus de l'œil.
  double get overviewMeasure => overview * 46;

  /// La hauteur des boutons. Jamais moins que ce qu'un doigt demande : un
  /// écran de 390 de haut les réduirait à 32.
  double get button => math.max(minButton, 60 * scale);
  static const double minButton = 48;

  double get playLabel => math.max(AppType.headline, 20 * scale);
  double get laterLabel => math.max(AppType.callout, 18 * scale);

  /// Le disque de lecture, au milieu de la grande image.
  double get disc => math.max(64, 120 * scale);

  /// La hauteur d'une ligne, arrondie au pixel du dessus : le moteur de texte
  /// arrondit chacune des siennes. Comptée à la fraction, une place prévue
  /// pour quatre lignes n'en portait que trois.
  static double lineHeight(TextScaler scaler, double size, double leading) =>
      (scaler.scale(size) * leading).ceilToDouble();

  /// La hauteur du bloc de texte : l'en-tête, [titleLines] lignes de titre et
  /// deux de résumé.
  double textHeight(TextScaler scaler, {required int titleLines}) =>
      lineHeight(scaler, label, labelLine) +
      gap +
      lineHeight(scaler, title, titleLine) * titleLines +
      gap +
      lineHeight(scaler, overview, overviewLine) * 2;
}
