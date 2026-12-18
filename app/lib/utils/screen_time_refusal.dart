import 'package:dio/dio.dart' show DioException;

import '../l10n/tr.dart';
import '../models/user.dart' show AccountRef;

/// Le serveur refuse une lecture parce que le temps d'écran est écoulé (423) :
/// ce qu'il faut en dire. Null pour toute autre erreur.
///
/// [child] est l'enfant à qui est l'appareil visé, quand un parent le pilote :
/// lui peut y faire quelque chose.
String? screenTimeRefusal(Object error, {AccountRef? child}) {
  if (error is! DioException || error.response?.statusCode != 423) return null;
  return child == null
      ? tr('Le temps d’écran de ce profil est écoulé.')
      : tr(
          'Le temps d’écran de {0} est écoulé. Accordez-lui du temps depuis '
          '« Mes enfants », dans les paramètres.',
          [child.username]);
}
