package com.projectplayer.onyx_push

import android.util.Log
import org.json.JSONException
import org.json.JSONObject
import org.unifiedpush.android.connector.FailedReason
import org.unifiedpush.android.connector.PushService
import org.unifiedpush.android.connector.data.PushEndpoint
import org.unifiedpush.android.connector.data.PushMessage

/**
 * Ce que Google remet à l'app, ouverte ou fermée. `instance` est l'identifiant
 * du compte sur l'appareil.
 */
class OnyxPushService : PushService() {
    override fun onMessage(message: PushMessage, instance: String) {
        // Un message que la clé de l'appareil n'ouvre pas ne vient pas de l'abonnement.
        if (!message.decrypted) return
        val store = PushStore(this)
        // Compte retiré de l'appareil hors ligne : son serveur ne le sait pas encore.
        val account = store.account(instance) ?: return
        val notice = parse(message.content) ?: return
        if (notice.kind !in account.kinds) return
        if (notice.kind == KIND_NEW_REQUEST) store.rememberAnnounced(instance, notice.id)
        PushNotifier(this).show(account, notice)
    }

    override fun onNewEndpoint(endpoint: PushEndpoint, instance: String) {
        val keys = endpoint.pubKeySet
        if (keys == null) {
            OnyxPushPlugin.settle(instance, "no_keys")
            return
        }
        PushStore(this).setEndpoint(instance, Endpoint(endpoint.url, keys.pubKey, keys.auth))
        OnyxPushPlugin.settle(instance, null)
    }

    override fun onRegistrationFailed(reason: FailedReason, instance: String) {
        OnyxPushPlugin.settle(instance, reason.name.lowercase())
    }

    override fun onUnregistered(instance: String) {
        PushStore(this).setEndpoint(instance, null)
    }

    private fun parse(content: ByteArray): Notice? = try {
        val json = JSONObject(String(content, Charsets.UTF_8))
        Notice(
            kind = json.getString("kind"),
            id = json.optInt("id"),
            title = json.getString("title"),
            body = json.getString("body"),
            mediaType = json.optString("media_type"),
            tmdbId = json.optInt("tmdb_id"),
            posterPath = if (json.isNull("poster_path")) null else json.getString("poster_path"),
        )
    } catch (error: JSONException) {
        Log.w("OnyxPush", "message illisible", error)
        null
    }
}
