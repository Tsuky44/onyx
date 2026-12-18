package com.projectplayer.onyx_player_android

/// La reprise d'un film part de l'image clé qui précède le point, pas du point
/// exact, tant qu'aucune image de la séance n'a été montrée.
///
/// **Pourquoi.** ExoPlayer ouvre un média à sa position de départ en lisant
/// depuis l'image clé précédente, puis décode et jette tout ce qui sépare
/// cette image du point demandé (`ProgressiveMediaPeriod` :
/// `getSeekPoints(…).first`, puis `setStartTimeUs`). Les `SeekParameters` n'y
/// changent rien : ils ne s'appliquent qu'à un saut sur une période déjà
/// préparée. Pour le MP4, media3 saute les images dont le point ne dépend pas
/// (`codecsToParseWithinGopSampleDependencies`) ; pour le Matroska, rien. Sur
/// un HEVC 4K à GOP long, ce sont des secondes de décodage avant la première
/// image, sur une puce de boîtier qui décode à peine plus vite que le temps
/// réel.
///
/// **Ce qu'on fait.** Une fois les pistes connues (la période est préparée),
/// un saut au même point en `PREVIOUS_SYNC` ramène la lecture sur l'image
/// clé, qui s'affiche dès qu'elle est décodée. C'est ce que fait mpv
/// (`hr-seek=no` jusqu'à la première image, voir `MpvPlaybackSession.open`) :
/// revoir deux secondes déjà vues ne coûte rien. Le contrôleur Dart s'y
/// attend (`AnnouncedPosition.landing`).
///
/// **Ce qu'on ne fait pas.** Après la première image de la séance (retour du
/// transcodage, changement de qualité), la reprise tombe à la seconde près.
/// Un saut demandé pendant le chargement annule le recalage. Un média sans
/// index n'est pas touché : un `PREVIOUS_SYNC` y ramènerait à 0.
internal class KeyframeStart {
    private var pendingMs: Long? = null
    private var pictureShown = false

    /// Une ouverture à [startPositionMs].
    fun arm(startPositionMs: Long) {
        pendingMs = if (!pictureShown && startPositionMs > 0) startPositionMs else null
    }

    /// Une image de la séance est à l'écran : la suite est précise.
    fun notePictureShown() {
        pictureShown = true
        pendingMs = null
    }

    /// Un saut, un arrêt ou une réouverture de l'appelant : son choix l'emporte.
    fun cancel() {
        pendingMs = null
    }

    /// Le point où sauter en `PREVIOUS_SYNC`, une seule fois, quand les pistes
    /// sont connues ; null sinon.
    fun take(tracksKnown: Boolean, seekable: Boolean): Long? {
        val target = pendingMs ?: return null
        if (!tracksKnown) return null
        pendingMs = null
        return if (seekable) target else null
    }
}
