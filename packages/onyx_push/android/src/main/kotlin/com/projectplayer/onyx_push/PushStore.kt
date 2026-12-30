package com.projectplayer.onyx_push

import android.content.Context
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** Où le serveur doit envoyer, et de quoi chiffrer pour cet appareil. */
data class Endpoint(val url: String, val p256dh: String, val auth: String)

/** Un compte abonné, tel que l'app l'a réglé. */
data class Account(
    val id: String,
    /** La clé publique du serveur pour laquelle l'abonnement vaut. */
    val vapid: String,
    val kinds: Set<String>,
    /**
     * « {0} — sur Chez Paul », ou null quand l'appareil n'a qu'un serveur. Ne sert
     * qu'aux messages qui le demandent ([Notice.nameServer]).
     */
    val bodyPattern: String?,
    val endpoint: Endpoint?,
) {
    /** Déconnecté de l'appareil : seul un nouveau mot de passe le concerne encore. */
    val signedOut get() = kinds == setOf(KIND_PASSWORD_RESET)
}

/**
 * Ce qu'il faut savoir pour afficher un message sans démarrer Flutter.
 *
 * Un fichier de préférences à part : le service et l'app l'écrivent dans le
 * même processus, sous un même verrou.
 */
class PushStore(context: Context) {
    private val prefs = context.getSharedPreferences("onyx_push", Context.MODE_PRIVATE)

    fun account(id: String): Account? = synchronized(lock) { read(id) }

    fun accounts(): Set<String> = synchronized(lock) {
        prefs.all.keys.filter { it.startsWith(ACCOUNT) }.map { it.removePrefix(ACCOUNT) }.toSet()
    }

    /** Écrit les réglages d'un compte sans toucher à son adresse, sauf si la clé a changé. */
    fun configure(id: String, vapid: String, kinds: Set<String>, bodyPattern: String?) = synchronized(lock) {
        val known = read(id)
        write(Account(id, vapid, kinds, bodyPattern, known?.endpoint?.takeIf { known.vapid == vapid }))
    }

    /**
     * Vaut tout de suite, serveur joignable ou non. Un compte dont le serveur
     * tient les réglages ([EVERY_KIND]) garde les siens.
     */
    fun setKinds(kinds: Set<String>) = synchronized(lock) {
        accounts().mapNotNull(::read).filter { EVERY_KIND !in it.kinds && !it.signedOut }
            .forEach { write(it.copy(kinds = kinds)) }
    }

    /**
     * Garde les clés d'un compte déconnecté, pour qu'un administrateur puisse lui
     * proposer un nouveau mot de passe. Il ne montre plus rien d'autre.
     */
    fun signOut(id: String) = synchronized(lock) {
        read(id)?.let { write(it.copy(kinds = setOf(KIND_PASSWORD_RESET))) }
    }

    fun setEndpoint(id: String, endpoint: Endpoint?) = synchronized(lock) {
        read(id)?.let { write(it.copy(endpoint = endpoint)) }
    }

    fun remove(id: String) = synchronized(lock) {
        prefs.edit().remove(ACCOUNT + id).commit()
    }

    /** Retient une demande annoncée, pour que l'app ne la redise pas en relevant le flux. */
    fun rememberAnnounced(accountId: String, request: Int) = synchronized(lock) {
        val entry = "$accountId|$request"
        val kept = (readAnnounced() - entry).takeLast(MAX_ANNOUNCED - 1) + entry
        prefs.edit().putString(ANNOUNCED, JSONArray(kept).toString()).commit()
    }

    fun announced(accountId: String): List<Int> = synchronized(lock) {
        readAnnounced().filter { it.substringBeforeLast('|') == accountId }
            .mapNotNull { it.substringAfterLast('|').toIntOrNull() }
    }

    private fun readAnnounced(): List<String> = readList(ANNOUNCED)

    /** Dit si la barre de cette notification a déjà été montrée ([wasSwept]). */
    fun downloadShown(notification: Int): Boolean = synchronized(lock) {
        "$notification" in readList(DOWNLOADS)
    }

    /** Retient cette notification tant qu'elle porte une barre ([running]). */
    fun rememberDownload(notification: Int, running: Boolean) = synchronized(lock) {
        val entry = "$notification"
        val known = readList(DOWNLOADS)
        if (running != entry in known) {
            val kept = if (running) known.takeLast(MAX_DOWNLOADS - 1) + entry else known - entry
            prefs.edit().putString(DOWNLOADS, JSONArray(kept).toString()).commit()
        }
    }

    private fun readList(key: String): List<String> = try {
        val array = JSONArray(prefs.getString(key, null) ?: "[]")
        List(array.length()) { array.getString(it) }
    } catch (_: JSONException) {
        // Liste perdue : au pire, une notification revient une fois.
        emptyList()
    }

    private fun read(id: String): Account? {
        val raw = prefs.getString(ACCOUNT + id, null) ?: return null
        return try {
            val json = JSONObject(raw)
            val kinds = json.getJSONArray("kinds")
            Account(
                id = id,
                vapid = json.getString("vapid"),
                kinds = List(kinds.length()) { kinds.getString(it) }.toSet(),
                bodyPattern = json.optString("body_pattern").ifEmpty { null },
                endpoint = json.optJSONObject("endpoint")?.let {
                    Endpoint(it.getString("url"), it.getString("p256dh"), it.getString("auth"))
                },
            )
        } catch (_: JSONException) {
            // L'app réabonne le compte à son prochain lancement.
            null
        }
    }

    // `commit` et non `apply` : le processus peut mourir dès le message traité.
    private fun write(account: Account) {
        val json = JSONObject()
            .put("vapid", account.vapid)
            .put("kinds", JSONArray(account.kinds.toList()))
            .put("body_pattern", account.bodyPattern ?: "")
        account.endpoint?.let {
            json.put("endpoint", JSONObject().put("url", it.url).put("p256dh", it.p256dh).put("auth", it.auth))
        }
        prefs.edit().putString(ACCOUNT + account.id, json.toString()).commit()
    }

    private companion object {
        val lock = Any()
        const val ACCOUNT = "account:"
        const val ANNOUNCED = "announced"
        const val MAX_ANNOUNCED = 200
        const val DOWNLOADS = "downloads"
        const val MAX_DOWNLOADS = 50
    }
}
