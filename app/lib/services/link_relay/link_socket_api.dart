import 'dart:typed_data';

/// Ce dont l'attente a besoin d'une connexion, et rien de plus.
abstract interface class LinkSocket {
  /// Les messages binaires reçus. Se termine quand la connexion se ferme.
  Stream<Uint8List> get letters;

  void send(String text);

  Future<void> close();
}

/// Ouvre une connexion. Lève une exception quand le passage ne répond pas.
typedef LinkSocketOpener = Future<LinkSocket> Function(Uri url);
