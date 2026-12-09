import 'playback_session.dart';

/// Inatteignable hors du navigateur — voir `tizen_playback_session.dart`.
PlaybackSession createTizenPlaybackSession() =>
    throw UnsupportedError('La session Tizen ne vit que dans un navigateur.');
