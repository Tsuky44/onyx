import '../../../l10n/tr.dart';
import '../../../models/media_subtitle_track.dart';
import '../../../models/media_tracks.dart';
import '../../../models/remote_state.dart';
import '../playback/playback_session.dart';

/// Les pistes du lecteur telles que la télécommande les montre, et le chemin
/// inverse : un identifiant reçu redevient le choix que ferait le menu
/// « Audio » ou « Sous-titres » du lecteur (`onyx_settings_menu_sections.dart`).
///
/// Le menu a trois sources : la liste du serveur (le cas courant), les pistes
/// du fichier en Direct Play quand le serveur n'en a pas, et les sous-titres
/// intégrés lus sur le fichier. Les identifiants le disent par leur préfixe :
/// `a` + indice pour l'audio du serveur, `l` + langue pour ses sous-titres,
/// `m` + identifiant du moteur pour une piste du fichier.

/// Le choix d'une piste, tel que le lecteur l'applique.
sealed class RemoteTrackChoice {
  const RemoteTrackChoice();
}

/// Une piste audio de la liste du serveur (`switchAudioTrack`).
final class ServerAudioChoice extends RemoteTrackChoice {
  const ServerAudioChoice(this.index);
  final int index;
}

/// Une piste du fichier, audio ou sous-titres (`setAudioTrack`,
/// `selectInternalSubtitle`).
final class EngineTrackChoice extends RemoteTrackChoice {
  const EngineTrackChoice(this.track);
  final PlaybackTrack track;
}

/// Des sous-titres de la liste du serveur, ou aucun (`setSubtitle`).
final class ServerSubtitleChoice extends RemoteTrackChoice {
  const ServerSubtitleChoice(this.lang);

  /// Null : désactivés.
  final String? lang;
}

final _wireId = RegExp(r'^[A-Za-z0-9._:-]{1,64}$');

/// [id] s'il peut voyager (voir `remotecast.ValidTrack`), sinon null : une
/// piste au nom exotique ne se propose pas plutôt que de faire refuser tout
/// l'état.
String? _wire(String id) => _wireId.hasMatch(id) ? id : null;

/// Les pistes audio, comme le menu du lecteur les liste.
List<RemoteTrack> remoteAudioTracks({
  required List<MediaAudioTrack>? server,
  required int selectedIndex,
  required List<PlaybackTrack> engine,
  required PlaybackTrack? engineCurrent,
}) {
  if (server != null && server.isNotEmpty) {
    return [
      for (var i = 0; i < server.length; i++)
        RemoteTrack(
          id: 'a$i',
          label: server[i].displayName,
          selected: i == selectedIndex,
        ),
    ];
  }
  return [
    for (var i = 0; i < engine.length; i++)
      if (engine[i].id != 'no' && _wire('m${engine[i].id}') != null)
        RemoteTrack(
          id: 'm${engine[i].id}',
          label: engine[i].title ??
              (engine[i].language != null
                  ? tr('Audio ({0})', [engine[i].language])
                  : tr('Audio {0}', [i + 1])),
          selected: engine[i] == engineCurrent,
        ),
  ];
}

/// Les sous-titres, comme le menu du lecteur les liste. Désactivés : aucune
/// piste choisie.
List<RemoteTrack> remoteSubtitleTracks({
  required bool embedded,
  required List<MediaSubtitleTrack> server,
  required String? serverSelected,
  required List<PlaybackTrack> engine,
  required PlaybackTrack? engineCurrent,
}) {
  if (embedded) {
    final subs = engine.where((t) => t.id != 'auto' && t.id != 'no').toList();
    return [
      for (var i = 0; i < subs.length; i++)
        if (_wire('m${subs[i].id}') != null)
          RemoteTrack(
            id: 'm${subs[i].id}',
            label: subs[i].title ??
                (subs[i].language != null
                    ? tr('Sous-titre ({0})', [subs[i].language])
                    : tr('Sous-titre {0}', [i + 1])),
            selected: subs[i] == engineCurrent,
          ),
    ];
  }
  return [
    for (final track in server)
      if (_wire('l${track.lang}') != null)
        RemoteTrack(
          id: 'l${track.lang}',
          label: track.displayName,
          selected: serverSelected == track.lang,
        ),
  ];
}

/// Le choix audio que désigne [id], null s'il ne désigne plus rien.
RemoteTrackChoice? remoteAudioChoice(
  String id, {
  required List<MediaAudioTrack>? server,
  required List<PlaybackTrack> engine,
}) {
  if (id.startsWith('a') && server != null) {
    final index = int.tryParse(id.substring(1));
    if (index != null && index >= 0 && index < server.length) {
      return ServerAudioChoice(index);
    }
    return null;
  }
  return _engineChoice(id, engine);
}

/// Le choix de sous-titres que désigne [id] ; vide les désactive.
RemoteTrackChoice? remoteSubtitleChoice(
  String id, {
  required bool embedded,
  required List<MediaSubtitleTrack> server,
  required List<PlaybackTrack> engine,
}) {
  if (embedded) {
    if (id.isEmpty) {
      final off = engine.where((t) => t.id == 'no');
      return off.isEmpty
          ? const ServerSubtitleChoice(null)
          : EngineTrackChoice(off.first);
    }
    return _engineChoice(id, engine);
  }
  if (id.isEmpty) return const ServerSubtitleChoice(null);
  if (!id.startsWith('l')) return null;
  final lang = id.substring(1);
  return server.any((t) => t.lang == lang) ? ServerSubtitleChoice(lang) : null;
}

RemoteTrackChoice? _engineChoice(String id, List<PlaybackTrack> engine) {
  if (!id.startsWith('m')) return null;
  final engineId = id.substring(1);
  for (final track in engine) {
    if (track.id == engineId) return EngineTrackChoice(track);
  }
  return null;
}
