package com.projectplayer.onyx_player_android

/// Poser ou retirer un sous-titre externe demande de rouvrir le média : il fait
/// partie du `MediaItem`. N'en retirer aucun ne demande rien.
///
/// Sans cette règle, « pas de sous-titres », que l'app envoie à chaque
/// lancement juste après l'ouverture puis à l'arrivée des pistes, rouvrait le
/// film à chaque fois : en-tête et index relus, plage de reprise jetée, et
/// départ sur l'image clé annulé (voir [KeyframeStart]).
internal fun subtitleChangeReopens(hadExternal: Boolean, vtt: String?): Boolean =
    hadExternal || !vtt.isNullOrBlank()
