import '../../../models/models.dart';
import '../../../services/playback_preferences_storage.dart';
import 'playback_session.dart';

/// Une session qui sait ouvrir un fichier droit sur une piste audio, désignée
/// par son index de flux dans le conteneur (AetherEngine).
///
/// Les autres moteurs changent de piste sans rien rouvrir ; celui-là
/// reconstruit sa session, environ une seconde d'attente (ADR-0093).
abstract interface class ExactAudioOpening {
  /// Vaut pour la prochaine ouverture seulement. Null : les langues préférées
  /// choisissent.
  set openingAudioStream(int? streamIndex);
}

/// L'index de flux de la piste [index] de [canonical], pour
/// [ExactAudioOpening]. Null quand le serveur ne le dit pas : deux pistes au
/// même index viennent d'un serveur qui ne les numérote pas.
int? audioStreamIndexOf(int index, List<MediaAudioTrack> canonical) {
  if (index < 0 || index >= canonical.length) return null;
  final stream = canonical[index].index;
  final sharing = canonical.where((track) => track.index == stream).length;
  return stream < 0 || sharing > 1 ? null : stream;
}

/// La piste audio du moteur qui correspond à celle que le serveur numérote.
///
/// Le client choisit une piste par son rang dans la liste du serveur, qui suit
/// le conteneur. Le moteur d'un téléviseur LG liste celles du fichier dans
/// l'ordre de son pipeline, que rien ne garantit identique : le rang seul
/// donnait alors l'anglais à qui avait demandé le français. Quand les deux
/// listes disent la langue de chaque piste, c'est donc elle qui désigne — le
/// rang parmi les pistes de la même langue départage un film à deux pistes
/// françaises. Sans langue lisible ou si les comptes divergent (un codec que le
/// moteur ignore), on retombe sur le rang dans la liste, comme avant.
PlaybackTrack? engineAudioTrackFor(
  int index,
  List<MediaAudioTrack> canonical,
  List<PlaybackTrack> engine,
) {
  if (engine.isEmpty || index < 0 || index >= canonical.length) return null;

  final language = _language(canonical[index].language);
  if (language != null) {
    final sameInCatalogue = [
      for (var i = 0; i < canonical.length; i++)
        if (_language(canonical[i].language) == language) i,
    ];
    final sameInEngine = [
      for (final track in engine)
        if (_language(track.language) == language) track,
    ];
    if (sameInEngine.length == sameInCatalogue.length) {
      return sameInEngine[sameInCatalogue.indexOf(index)];
    }
  }
  return engine[index.clamp(0, engine.length - 1)];
}

String? _language(String? code) =>
    PlaybackPreferencesStorage.normalizeLangCode(code);
