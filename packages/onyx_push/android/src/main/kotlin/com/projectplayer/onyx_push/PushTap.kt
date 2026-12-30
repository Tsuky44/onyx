package com.projectplayer.onyx_push

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * De la notification à l'app : ce qu'il faut pour ouvrir le bon écran, posé
 * dans l'intention et relu par `OnyxPush.takeTap`.
 *
 * Les boutons ouvrent l'app au lieu d'agir en silence : depuis Android 12 un
 * bouton ne peut plus lancer l'app en passant par un service, et « Regarder »
 * comme « Refuser » (qui demande un motif) ont besoin d'elle.
 */
internal object PushTap {
    // Une action à nous : l'intention du lanceur, identique, ne ferait que
    // ramener l'app devant sans lui remettre ce qu'on a touché.
    private const val ACTION = "com.projectplayer.onyx_push.TAP"
    private const val NOTIFICATION = "onyx_push_notification"
    private const val ACCOUNT = "onyx_push_account"
    private const val ROUTE = "onyx_push_route"
    private const val BUTTON = "onyx_push_action"
    private const val TITLE = "onyx_push_title"
    private const val THREAD = "onyx_push_thread"
    private const val MEDIA_TYPE = "onyx_push_media_type"
    private const val TMDB_ID = "onyx_push_tmdb_id"
    private const val POSTER = "onyx_push_poster_path"

    /** [button] est vide pour la notification elle-même. */
    fun open(context: Context, account: String, id: Int, notice: Notice, button: String): PendingIntent? {
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        intent.setAction(ACTION)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(ACCOUNT, account)
            .putExtra(ROUTE, notice.route)
            .putExtra(BUTTON, button)
            .putExtra(TITLE, notice.mediaTitle.ifEmpty { notice.title })
            .putExtra(THREAD, notice.thread)
            .putExtra(MEDIA_TYPE, notice.mediaType)
            .putExtra(TMDB_ID, notice.tmdbId)
            .putExtra(POSTER, notice.posterPath)
        if (leavesOnceOpened(notice)) intent.putExtra(NOTIFICATION, id)
        // Android ne distingue pas deux intentions par leurs extras : un code par
        // notification et par bouton, sinon toutes ouvriraient la dernière.
        return PendingIntent.getActivity(
            context, fnv1a("$id|$button"), intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** Null quand [intent] ne vient pas d'une notification. Les clés sont celles de `OnyxPush.takeTap`. */
    fun read(intent: Intent): Map<String, Any?>? {
        val account = intent.getStringExtra(ACCOUNT) ?: return null
        return mapOf(
            "account" to account,
            "route" to intent.getStringExtra(ROUTE),
            "action" to intent.getStringExtra(BUTTON),
            "title" to intent.getStringExtra(TITLE),
            "thread" to intent.getStringExtra(THREAD),
            "media_type" to intent.getStringExtra(MEDIA_TYPE),
            "tmdb_id" to intent.getIntExtra(TMDB_ID, 0),
            "poster_path" to intent.getStringExtra(POSTER),
        )
    }

    /**
     * Une fois lue, elle ne se relit pas quand l'écran tourne. La notification
     * s'en va aussi, sauf un téléchargement : Android ne retire que celle qu'on
     * touche, pas celle dont on touche un bouton.
     */
    fun clear(context: Context, intent: Intent) {
        if (intent.hasExtra(NOTIFICATION)) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(intent.getIntExtra(NOTIFICATION, 0))
        }
        intent.removeExtra(ACCOUNT)
    }
}
