package com.projectplayer.onyx_push

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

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
    /** La famille des réglages, d'où vient le canal. Vide d'un serveur plus ancien. */
    val category: String = "",
    /** Ce qui n'a qu'une notification : une demande garde la sienne jusqu'au bout. */
    val thread: String = "",
    /** L'écran qu'ouvre la notification, tel que le serveur le nomme. */
    val route: String = "",
    val steps: List<Step> = emptyList(),
    val facts: List<Fact> = emptyList(),
    val actions: List<Action> = emptyList(),
    /** De 0 à 100, ou null quand rien ne se télécharge. */
    val progress: Int? = null,
    /** Une étape qui avance : elle met à jour sans sonner. */
    val quiet: Boolean = false,
    /** Le nom du film ou de la série, là où [title] est une phrase. */
    val mediaTitle: String = "",
) {
    /** Une étape du parcours d'une demande, et son heure (« 20:41 ») quand elle est passée. */
    data class Step(val label: String, val at: String?, val state: String)

    data class Fact(val label: String, val value: String)

    data class Action(val id: String, val label: String)

    companion object {
        /** Lève une [JSONException] quand le message n'est pas celui du contrat. */
        fun parse(content: String): Notice {
            val json = JSONObject(content)
            return Notice(
                kind = json.getString("kind"),
                id = json.optInt("id"),
                title = json.getString("title"),
                body = json.getString("body"),
                mediaType = json.optString("media_type"),
                tmdbId = json.optInt("tmdb_id"),
                posterPath = json.textOrNull("poster_path"),
                category = json.optString("category"),
                thread = json.optString("thread"),
                route = json.optString("route"),
                steps = json.optJSONArray("steps").map {
                    Step(it.getString("label"), it.optString("at").ifEmpty { null }, it.optString("state"))
                },
                facts = json.optJSONArray("facts").map { Fact(it.getString("label"), it.getString("value")) },
                actions = json.optJSONArray("actions").map { Action(it.getString("id"), it.getString("label")) },
                progress = if (json.isNull("progress")) null else json.getInt("progress").coerceIn(0, 100),
                quiet = json.optBoolean("quiet"),
                mediaTitle = json.optString("media_title"),
            )
        }

        private fun JSONObject.textOrNull(name: String): String? = if (isNull(name)) null else getString(name)

        private fun <T> JSONArray?.map(read: (JSONObject) -> T): List<T> =
            if (this == null) emptyList() else List(length()) { read(getJSONObject(it)) }
    }
}

const val STEP_DONE = "done"
const val STEP_CURRENT = "current"
const val STEP_FAILED = "failed"

/** La sorte qui les vaut toutes : le serveur du compte tient les réglages. */
const val EVERY_KIND = "*"
const val KIND_NEW_REQUEST = "new_request"
const val KIND_TONIGHT = "tonight_idea"

/**
 * L'identifiant de la notification : la même annonce se remplace au lieu de
 * s'empiler.
 *
 * Pour une nouvelle demande, c'est exactement `NewRequestAlert.notificationId`
 * du Dart : l'app l'annonce aussi quand elle relève le flux elle-même. Ailleurs,
 * le fil : « disponible » remplace « acceptée ». Un serveur plus ancien n'en
 * donne pas, le titre en tient lieu.
 */
fun notificationId(account: String, notice: Notice): Int = when {
    notice.kind == KIND_NEW_REQUEST -> fnv1a("request|$account|${notice.id}")
    notice.thread.isNotEmpty() -> fnv1a("thread|$account|${notice.thread}")
    else -> fnv1a("${notice.kind}|$account|${notice.mediaType}|${notice.tmdbId}")
}

/**
 * Le texte d'une notification dépliée sans affiche : le parcours et les
 * informations s'écrivent sous le message.
 */
fun expandedText(notice: Notice, body: String): String {
    val steps = notice.steps.filter { it.state != "todo" }.joinToString(", ") { step ->
        step.at?.let { "${step.label} $it" } ?: step.label
    }
    return (listOf(body, steps) + notice.facts.map { "${it.label} : ${it.value}" })
        .filter { it.isNotEmpty() }.joinToString("\n")
}

internal fun fnv1a(text: String): Int {
    var hash = 0x811c9dc5.toInt()
    for (unit in text) hash = (hash xor unit.code) * 0x01000193
    return hash and 0x7fffffff
}

/** L'adresse de l'affiche, comme `tmdbImageUrl` du Dart. */
fun posterUrl(path: String?, size: String = "w342"): String? {
    val value = path?.trim().orEmpty()
    return when {
        value.isEmpty() -> null
        value.startsWith("https://") || value.startsWith("http://") -> value
        else -> "https://image.tmdb.org/t/p/$size$value"
    }
}
