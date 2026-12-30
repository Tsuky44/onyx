package com.projectplayer.onyx_push

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

/**
 * Affiche un message sans moteur Flutter : app fermée, en démarrer un coûte
 * plus d'une seconde et des dizaines de Mo, pour trois lignes de texte.
 *
 * L'apparence est celle d'`OnyxNotifications.showRequest` ; les canaux et
 * l'icône sont les mêmes, ce que garde `app/test/push_wiring_test.dart`.
 */
class PushNotifier(private val context: Context) {
    private val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    /** Faux quand l'utilisateur les a coupées, ou pas encore permises. */
    fun allowed() = Build.VERSION.SDK_INT < Build.VERSION_CODES.N || manager.areNotificationsEnabled()

    /** Recréer un canal ne change que son nom : les réglages de l'utilisateur restent. */
    fun ensureChannel(id: String, name: String, description: String, silent: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val importance = if (silent) NotificationManager.IMPORTANCE_LOW else NotificationManager.IMPORTANCE_DEFAULT
        manager.createNotificationChannel(
            NotificationChannel(id, name, importance).also {
                it.description = description
            },
        )
    }

    /**
     * L'affiche d'une étape précédente est déjà là : tout part d'un coup. Sinon
     * le texte part tout de suite, et l'affiche complète la même notification
     * quand elle arrive : l'attendre retarderait l'annonce, et la perdrait si
     * Android rendort l'app entre-temps.
     */
    fun show(account: Account, notice: Notice) {
        val id = notificationId(account.id, notice)
        val current = shown(id)
        val store = PushStore(context)
        if (wasSwept(notice, current != null, store.downloadShown(id))) return
        store.rememberDownload(id, notice.progress != null)
        val body = shownBody(notice, account.bodyPattern)
        val channel = channel(notice, current)
        // Android range par heure : redatée à chaque pourcentage, elle passerait
        // sans cesse devant les autres.
        val since = if (notice.quiet) current?.`when` else null
        val turn = turns.incrementAndGet()
        latest[id] = turn
        val posters = PosterCache(context)
        val url = posterUrl(notice.posterPath, "w780")
        val saved = url?.let(posters::saved)
        manager.notify(id, build(account.id, id, notice, body, channel, since, saved, again = false))
        if (url == null || saved != null) return
        thread(name = "onyx-push-poster") {
            val poster = posters.load(url) ?: return@thread
            // L'étape d'après est arrivée pendant le chargement : la nôtre la
            // ferait reculer.
            if (latest[id] != turn) return@thread
            // Balayée entre-temps : la reposer la ferait revenir.
            if (shown(id) == null) return@thread
            manager.notify(id, build(account.id, id, notice, body, channel, since, poster, again = true))
        }
    }

    private fun shown(id: Int): Notification? =
        manager.activeNotifications.firstOrNull { it.id == id }?.notification

    /**
     * Un pourcentage qui avance reste sur le canal de la notification affichée :
     * changer de canal la ferait quitter sa place pour les silencieuses.
     */
    private fun channel(notice: Notice, current: Notification?): String {
        if (notice.quiet && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            current?.channelId?.let { return it }
        }
        return channel(notice)
    }

    private fun channel(notice: Notice): String = when {
        notice.quiet -> CHANNEL_PROGRESS
        notice.kind == KIND_NEW_REQUEST -> CHANNEL_NEW_REQUESTS
        notice.kind == KIND_TONIGHT -> CHANNEL_TONIGHT
        else -> when (notice.category) {
            "series" -> CHANNEL_NEW_EPISODES
            "lists" -> CHANNEL_TONIGHT
            "admin" -> CHANNEL_NEW_REQUESTS
            "together" -> CHANNEL_TOGETHER
            "account" -> CHANNEL_ACCOUNT
            "family" -> CHANNEL_FAMILY
            else -> CHANNEL_MY_REQUESTS
        }
    }

    /**
     * [since] : l'heure à garder, null pour maintenant. [again] : la même étape,
     * que son affiche vient compléter.
     */
    private fun build(
        account: String, id: Int, notice: Notice, body: String, channel: String, since: Long?, poster: Bitmap?,
        again: Boolean,
    ): Notification {
        val icon = context.resources.getIdentifier(SMALL_ICON, "drawable", context.packageName)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(icon)
            .setContentTitle(notice.title)
            .setContentText(body)
            .setAutoCancel(leavesOnceOpened(notice))
            .setWhen(since ?: System.currentTimeMillis())
            .setShowWhen(true)
            // Le même identifiant revient avec l'affiche, ou quand l'app relève la
            // même demande : une seule sonnerie.
            .setOnlyAlertOnce(notice.kind == KIND_NEW_REQUEST || notice.quiet || again)
        val card = NoticeCard(context)
        if (poster != null) builder.setLargeIcon(card.icon(poster))
        // La seule barre : la carte dépliée n'en dessine pas une seconde.
        notice.progress?.let { builder.setProgress(100, it, false) }
        val expanded = expandedText(notice, body)
        if (poster == null || !fitsUnderPicture(notice, body)) {
            builder.setStyle(Notification.BigTextStyle().bigText(expanded))
        } else {
            val style = Notification.BigPictureStyle().bigPicture(card.draw(poster, notice))
                .bigLargeIcon(null as Bitmap?).setBigContentTitle(notice.title).setSummaryText(body.replace("\n", " · "))
            // Ce que l'image écrit, un lecteur d'écran doit pouvoir le dire.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) style.setContentDescription(expanded)
            builder.setStyle(style)
        }
        PushTap.open(context, account, id, notice, "")?.let(builder::setContentIntent)
        // Android n'en montre pas plus de trois.
        for (action in notice.actions.take(3)) {
            val open = PushTap.open(context, account, id, notice, action.id) ?: continue
            @Suppress("DEPRECATION")
            builder.addAction(Notification.Action.Builder(icon, action.label, open).build())
        }
        return builder.build()
    }

    companion object {
        const val CHANNEL_NEW_REQUESTS = "new_requests"
        const val CHANNEL_MY_REQUESTS = "my_requests"
        const val CHANNEL_TONIGHT = "tonight_idea"
        const val CHANNEL_NEW_EPISODES = "new_episodes"
        const val CHANNEL_TOGETHER = "together"
        const val CHANNEL_ACCOUNT = "account"
        const val CHANNEL_FAMILY = "family"
        const val CHANNEL_PROGRESS = "request_progress"

        /** Le dernier message reçu pour chaque notification, dans l'ordre d'arrivée. */
        private val latest = ConcurrentHashMap<Int, Long>()
        private val turns = AtomicLong()
        const val SMALL_ICON = "ic_stat_onyx"
    }
}
