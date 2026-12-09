/// Passerelle vers les API système d'un téléviseur Samsung (Tizen).
///
/// Regroupe en un seul point les appels propres au moteur Tizen : fermeture
/// propre demandée par la QA du Samsung TV Store (`tizen.application.exit`),
/// détection de `webapis.avplay`, nom du modèle et transparence du plan vidéo.
/// Hors du navigateur, toutes les méthodes sont des non-opérations sûres.
library;

export 'tizen_host_io.dart'
    if (dart.library.js_interop) 'tizen_host_web.dart';
