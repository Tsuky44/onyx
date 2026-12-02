import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../models/profile_avatar.dart';
import '../../models/server_account.dart';
import '../../services/api_client.dart';
import '../../services/avatar_image.dart';
import '../../services/avatar_photo_cache.dart';

/// Ce que donne le choix d'une photo de profil : l'image prête à partir, ou
/// ce qui a empêché de la préparer.
typedef AvatarPhotoPick = ({Uint8List? png, String? error});

/// Fait choisir une image à l'utilisateur, puis la recadre et la réduit comme
/// le serveur l'attend (384 px de côté, en PNG). `png` et `error` sont nuls
/// quand il renonce. Partagé par « Qui regarde ? » et « Modifier le profil ».
Future<AvatarPhotoPick> pickAvatarPhoto() async {
  PlatformFile? picked;
  try {
    picked = await FilePicker.pickFile(type: FileType.image);
  } catch (e) {
    debugPrint('pickAvatarPhoto: picker: $e');
    return (png: null, error: tr('Sélecteur de fichiers indisponible.'));
  }
  if (picked == null) return (png: null, error: null);
  try {
    return (
      png: await squareAvatarPng(await picked.readAsBytes()),
      error: null
    );
  } on FormatException {
    return (png: null, error: tr('Ce fichier n’est pas une image lisible.'));
  }
}

/// Envoie la photo de [account] et la garde en cache, pour qu'elle
/// s'affiche sans être retéléchargée.
Future<User> uploadAvatarPhotoCached(
    ApiClient api, ServerAccount account, Uint8List png) async {
  final user = await api.uploadAvatarPhoto(account, png);
  final shown = ProfileAvatar.parse(user.avatar);
  if (shown is PhotoAvatar) AvatarPhotoCache.put(account, shown.version, png);
  return user;
}
