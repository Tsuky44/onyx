package com.projectplayer.onyx_push

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.util.Log
import java.net.HttpURLConnection
import java.net.URL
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
    fun ensureChannel(id: String, name: String, description: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        manager.createNotificationChannel(
            NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT).also {
                it.description = description
            },
        )
    }

    /**
     * Le texte part tout de suite ; l'affiche complète la même notification si
     * elle arrive. L'attendre retarderait l'annonce, et la perdrait si Android
     * rendort l'app entre-temps.
     */
    fun show(account: Account, notice: Notice) {
        val id = notificationId(account.id, notice)
        val body = account.bodyPattern?.replace("{0}", notice.body) ?: notice.body
        manager.notify(id, build(notice, body, null))
        val url = posterUrl(notice.posterPath) ?: return
        thread(name = "onyx-push-poster") {
            val poster = loadPoster(url) ?: return@thread
            // Balayée entre-temps : la reposer la ferait revenir.
            if (manager.activeNotifications.none { it.id == id }) return@thread
            manager.notify(id, build(notice, body, poster))
        }
    }

    private fun build(notice: Notice, body: String, poster: Bitmap?): Notification {
        val channel = when (notice.kind) {
            KIND_NEW_REQUEST -> CHANNEL_NEW_REQUESTS
            KIND_TONIGHT -> CHANNEL_TONIGHT
            else -> CHANNEL_MY_REQUESTS
        }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(context.resources.getIdentifier(SMALL_ICON, "drawable", context.packageName))
            .setContentTitle(notice.title)
            .setContentText(body)
            .setAutoCancel(true)
            // Le même identifiant revient avec l'affiche, ou quand l'app relève la
            // même demande : une seule sonnerie.
            .setOnlyAlertOnce(notice.kind == KIND_NEW_REQUEST || poster != null)
        if (poster != null) builder.setLargeIcon(poster)
        // Un texte de plusieurs lignes (le motif d'un refus) passe avant l'image.
        if (poster == null || body.contains('\n')) {
            builder.setStyle(Notification.BigTextStyle().bigText(body))
        } else {
            builder.setStyle(
                Notification.BigPictureStyle().bigPicture(poster).bigLargeIcon(null as Bitmap?)
                    .setBigContentTitle(notice.title).setSummaryText(body),
            )
        }
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            builder.setContentIntent(
                PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
            )
        }
        return builder.build()
    }

    private fun loadPoster(url: String): Bitmap? = try {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 4_000
        connection.readTimeout = 6_000
        try {
            val bytes = connection.inputStream.use { it.readNBytesCompat(MAX_POSTER + 1) }
            if (bytes.size > MAX_POSTER) null else BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } finally {
            connection.disconnect()
        }
    } catch (error: Exception) {
        // La notification est déjà là, sans affiche.
        Log.d(TAG, "affiche non chargée (${error.javaClass.simpleName})")
        null
    }

    private fun java.io.InputStream.readNBytesCompat(limit: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(16 shl 10)
        while (out.size() < limit) {
            val read = read(buffer, 0, minOf(buffer.size, limit - out.size()))
            if (read < 0) break
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }

    companion object {
        private const val TAG = "OnyxPush"
        private const val MAX_POSTER = 2 shl 20
        const val CHANNEL_NEW_REQUESTS = "new_requests"
        const val CHANNEL_MY_REQUESTS = "my_requests"
        const val CHANNEL_TONIGHT = "tonight_idea"
        const val SMALL_ICON = "ic_stat_onyx"
    }
}
