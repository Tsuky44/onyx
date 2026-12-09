/// [PlaybackSession] d'un téléviseur Samsung (Tizen).
///
/// Utilise `webapis.avplay` en Direct Play matériel (MKV, HEVC 10 bits,
/// HDR10/HDR10+, pistes audio multiples) et se rabat sur `<video>` + `hls.js`
/// local pour les sessions HLS ou hors environnement `$WEBAPIS`. Hors du
/// navigateur, ce point d'entrée n'est jamais appelé (`AppPlatform.isTizen`
/// y vaut `false`).
library;

export 'tizen_playback_session_io.dart'
    if (dart.library.js_interop) 'tizen_playback_session_web.dart';
