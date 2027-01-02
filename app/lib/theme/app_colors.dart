import 'package:material_ui/material_ui.dart';

/// Quiet Premium tokens — OLED charcoal stage, blue accent sparingly, white focus.
abstract final class AppColors {
  static const background = Color(0xFF0A0A0A);
  static const surface = Color(0xFF141414);
  static const surfaceElevated = Color(0xFF1C1C1C);
  static const surfaceHover = Color(0xFF252525);
  static const border = Color(0xFF2C2C2E);

  /// Interactive accent (selection, links). Not a fill wash, not the focus.
  static const primary = Color(0xFF0A84FF);
  static const accent = Color(0xFF0A84FF);
  static const accentMuted = Color(0xFF64B5FF);

  static const onAccent = Color(0xFFFFFFFF);

  /// L'anneau de focus (télécommande, clavier) : blanc, pas bleu. Le bleu se
  /// confondait avec l'accent des boutons pleins et des sélections, et sur une
  /// affiche il criait plus que l'image. Voir ADR-0111.
  static const focus = Color(0xFFF5F5F7);

  static const textPrimary = Color(0xFFF5F5F7);
  static const textSecondary = Color(0xFFA1A1A6);
  static const textMuted = Color(0xFF6E6E73);

  /// Le bleu de « Demander » (saison pas encore demandée), comme MediaHub :
  /// plus franc que l'accent, qui reste réservé au focus.
  static const request = Color(0xFF2F6FE4);

  static const progress = Color(0xFF0A84FF);
  static const success = Color(0xFF30D158);

  /// Ce qui se lit sur un aplat [success] : un vert presque noir, plus net que
  /// le blanc sur ce vert clair.
  static const onSuccess = Color(0xFF06210E);
  static const warning = Color(0xFFFF9F0A);
  static const error = Color(0xFFFF453A);

  /// L'étoile des notes : l'or que le public associe aux notes de films,
  /// réservé à ce seul usage.
  static const rating = Color(0xFFF5C518);

  /// Le rouge du bouton Fermer survolé de Windows 11, et non [error] : c'est
  /// celui que la main attend en visant le coin d'une fenêtre (ADR-0157).
  static const windowClose = Color(0xFFC42B1C);

  /// Le vert de la pastille TMDB, dans la colonne d'informations des fiches.
  static const tmdb = Color(0xFF01D277);

  static const gradientBottom = Color(0xFF0A0A0A);
  static const gradientTop = Colors.transparent;

  static const navBackground = Color(0xE6141414);

  /// Le voile d'une affiche absente du serveur (titres similaires, listes,
  /// épisodes pas encore là), posé en `BlendMode.darken` sur l'image même :
  /// un seul gris pour dire « pas là » partout.
  static const unavailableTint = Color(0x73000000);

  /// L'affiche d'un film vu, sur la page d'une saga : ce gris retire les deux
  /// tiers de ses couleurs (`BlendMode.saturation`), puis [watchedVeil]
  /// l'assombrit. Un titre absent garde les siennes sous [unavailableTint] :
  /// les deux ne se confondent pas.
  static const watchedTint = Color(0xA6808080);
  static const watchedVeil = Color(0x80000000);

  /// Le fond d'une pastille de texte posée sur une affiche (le statut d'une
  /// demande) : presque opaque, pour qu'un mot de 10 px se lise sur une
  /// affiche claire comme sur une sombre.
  static const posterTag = Color(0xD10A0A0A);

  /// Le voile de la recherche du bureau, posé sur la page floutée : assez
  /// dense pour que les affiches des résultats ne se mêlent pas à celles de
  /// dessous, assez léger pour qu'on reconnaisse encore la page qu'on a
  /// quittée.
  static const searchVeil = Color(0xC70A0A0A);

  /// Le même voile sans flou (mode léger) : presque opaque, sans quoi les
  /// deux couches d'affiches se lisaient en même temps.
  static const searchVeilLite = Color(0xF50A0A0A);

  /// Les pastilles de « Qui regarde ? » : une teinte par personne, pour la
  /// reconnaître de loin avant d'avoir lu son nom. Assourdies, pour que le
  /// focus bleu reste la seule chose qui ressorte.
  static const profileTints = [
    Color(0xFF3A6EA5),
    Color(0xFF3F8F5E),
    Color(0xFFB07A2E),
    Color(0xFF8A5AAE),
    Color(0xFFA8485E),
    Color(0xFF3E8C96),
  ];

  /// Hairline glass edge highlight.
  /// Les huit titres les plus regardés dans les graphiques de « Mes stats »,
  /// dans cet ordre, jamais recyclés : un neuvième titre est gris. Validées
  /// sur [surface] pour rester distinctes côte à côte, daltonisme compris.
  static const statsTitles = [
    Color(0xFF338CED),
    Color(0xFFE76624),
    Color(0xFF00A888),
    Color(0xFFD28E05),
    Color(0xFFE24D8B),
    Color(0xFF0AAC23),
    Color(0xFF9887EF),
    Color(0xFFEB6263),
  ];

  /// Les mêmes teintes assombries, en fond des cases de la mosaïque : le texte
  /// blanc y garde un contraste d'au moins 4,6:1.
  static const statsTiles = [
    Color(0xFF2964A5),
    Color(0xFF9F4A1F),
    Color(0xFF08705C),
    Color(0xFF845C0B),
    Color(0xFFA43C67),
    Color(0xFF0E721D),
    Color(0xFF665B9C),
    Color(0xFFA04747),
  ];

  /// Les titres suivants, puis le groupe « Autres titres » ; en graphique et en
  /// case de mosaïque.
  static const statsRest = Color(0xFF8E8E93);
  static const statsRestTile = Color(0xFF636367);
  static const statsOthers = Color(0xFF6E6E73);
  static const statsOthersTile = Color(0xFF5C5C60);

  /// La part d'une barre que les filtres ou le survol n'éclairent pas.
  static const statsUnlit = Color(0xFF3A3A3C);

  /// Les familles d'appareils de « Mon compte ». Validées ensemble sur
  /// [surface] ; l'icône les accompagne toujours.
  static const deviceComputer = Color(0xFF338CED);
  static const devicePhone = Color(0xFF00A888);
  static const deviceTv = Color(0xFFE76624);
  static const deviceBrowser = Color(0xFFC85BD6);

  static Color get glassBorder => Colors.white.withValues(alpha: 0.08);
  static Color get glassFill => Colors.white.withValues(alpha: 0.06);
  static Color get glassFillStrong => Colors.black.withValues(alpha: 0.45);
}
