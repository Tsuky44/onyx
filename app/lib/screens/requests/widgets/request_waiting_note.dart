import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';

/// Pourquoi rien ne se télécharge encore, tel que le compagnon le dit
/// (« release non disponible au téléchargement »), dans la couleur de
/// l'attente.
///
/// Écrite en gris de 11 ou 12 px sous un parcours orange, la raison passait
/// pour une mention technique : c'est pourtant elle qui répond à « pourquoi
/// ça n'avance pas ? ». La carte de « Mes demandes », le bandeau de l'onglet
/// et la fiche la dessinent ici, pour qu'elle se reconnaisse d'un écran à
/// l'autre. L'horloge est celle de la pastille « En attente » : la raison ne
/// repose pas sur la couleur seule, et l'icône, sans libellé, ne s'ajoute pas
/// à ce que le lecteur d'écran lit.
class RequestWaitingNote extends StatelessWidget {
  const RequestWaitingNote({
    super.key,
    required this.message,
    this.dotCenter = iconSize / 2,
    this.maxLines = 3,
  }) : assert(dotCenter >= iconSize / 2);

  /// La raison, telle que le serveur la rend : celle du compagnon, précisée
  /// des dates de sortie quand il les connaît.
  final String message;

  /// Sous un parcours, l'abscisse du centre de son premier point
  /// (`RequestJourneyTrack.firstDotCenter`) : l'icône se pose dessous, dans
  /// l'axe du point et de « Demandé ». Sans parcours, la note part du bord.
  final double dotCenter;
  final int maxLines;

  static const double iconSize = 14;

  /// L'interligne, qui donne aussi à l'icône la hauteur de la première ligne :
  /// elle reste en face d'elle quand la raison en prend plusieurs.
  static const double _lineHeight = 1.3;

  /// Le compagnon écrit sa raison comme un fragment, sans majuscule : seule,
  /// elle se lit comme une phrase. Le reste n'est pas touché.
  static String sentence(String message) {
    final text = message.trim();
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final text = sentence(message);
    // Une raison vide ne laisse pas une horloge seule.
    if (text.isEmpty) return const SizedBox.shrink();
    final line =
        MediaQuery.textScalerOf(context).scale(AppType.subhead) * _lineHeight;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: dotCenter - iconSize / 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: iconSize,
            height: line,
            child: const Icon(
              AppIcons.schedule,
              size: iconSize,
              color: AppColors.warning,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w600,
                height: _lineHeight,
                color: AppColors.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
