package com.projectplayer.onyx_push

/** Ce que le serveur a chiffré pour l'appareil. Voir `contract/push_message.json`. */
data class Notice(
    val kind: String,
    /** La demande, dans le flux que l'app relève. 0 quand il n'y en a pas. */
    val id: Int,
    val title: String,
    val body: String,
    val mediaType: String,
    val tmdbId: Int,
    val posterPath: String?,
)

const val KIND_NEW_REQUEST = "new_request"
const val KIND_TONIGHT = "tonight_idea"

/**
 * L'identifiant de la notification : la même annonce se remplace au lieu de
 * s'empiler.
 *
 * Pour une nouvelle demande, c'est exactement `NewRequestAlert.notificationId`
 * du Dart : l'app l'annonce aussi quand elle relève le flux elle-même. Ailleurs,
 * le titre : « disponible » remplace « acceptée ».
 */
fun notificationId(account: String, notice: Notice): Int =
    if (notice.kind == KIND_NEW_REQUEST) {
        fnv1a("request|$account|${notice.id}")
    } else {
        fnv1a("${notice.kind}|$account|${notice.mediaType}|${notice.tmdbId}")
    }

private fun fnv1a(text: String): Int {
    var hash = 0x811c9dc5.toInt()
    for (unit in text) hash = (hash xor unit.code) * 0x01000193
    return hash and 0x7fffffff
}

/** L'adresse de l'affiche, comme `tmdbImageUrl` du Dart. */
fun posterUrl(path: String?): String? {
    val value = path?.trim().orEmpty()
    return when {
        value.isEmpty() -> null
        value.startsWith("https://") || value.startsWith("http://") -> value
        else -> "https://image.tmdb.org/t/p/w342$value"
    }
}
