package com.projectplayer.onyx_push

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Base64
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import org.unifiedpush.android.connector.UnifiedPush
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import kotlin.concurrent.thread

/**
 * Le canal `onyx/push` : abonner et désabonner les comptes de l'appareil, et
 * dire à l'app quelle notification on vient de toucher.
 */
class OnyxPushPlugin :
    FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware, PluginRegistry.NewIntentListener {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private lateinit var store: PushStore
    private var activity: ActivityPluginBinding? = null

    /** La notification touchée que l'app n'a pas encore lue. */
    private var tap: Map<String, Any?>? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        store = PushStore(context)
        channel = MethodChannel(binding.binaryMessenger, "onyx/push")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addOnNewIntentListener(this)
        // Rouverte depuis les apps récentes, l'activité garde l'intention d'une
        // notification touchée la veille : elle ne vaut plus.
        val intent = binding.activity.intent ?: return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) take(intent)
    }

    override fun onDetachedFromActivity() {
        activity?.removeOnNewIntentListener(this)
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onNewIntent(intent: Intent): Boolean {
        if (take(intent)) channel.invokeMethod("tapped", null)
        // D'autres modules lisent la même intention.
        return false
    }

    private fun take(intent: Intent): Boolean {
        val touched = PushTap.read(intent) ?: return false
        tap = touched
        PushTap.clear(context, intent)
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // S'abonner pour des messages que le système cacherait ferait passer
            // l'app, aux yeux de Google, pour une qui réveille le téléphone en vain.
            "isAvailable" -> result.success(googleServices() && PushNotifier(context).allowed())
            "ensureChannel" -> {
                PushNotifier(context).ensureChannel(
                    call.text("id"), call.text("name"), call.text("description"),
                    silent = call.argument<Boolean>("silent") == true,
                )
                result.success(null)
            }
            "framePoster" -> framePoster(requireNotNull(call.argument<ByteArray>("poster")) { "poster" }, result)
            "subscribe" -> subscribe(call, result)
            "signOut" -> {
                store.signOut(call.text("account"))
                result.success(null)
            }
            "unsubscribe" -> {
                val account = call.text("account")
                UnifiedPush.unregister(context, account)
                store.remove(account)
                result.success(null)
            }
            "setKinds" -> {
                store.setKinds(call.argument<List<String>>("kinds").orEmpty().toSet())
                result.success(null)
            }
            "takeTap" -> {
                result.success(tap)
                tap = null
            }
            "accounts" -> result.success(store.accounts().toList())
            "announced" -> result.success(store.announced(call.text("account")))
            else -> result.notImplemented()
        }
    }

    /** Les images d'une notification que le Dart affiche lui-même. Null : illisible. */
    private fun framePoster(bytes: ByteArray, result: MethodChannel.Result) {
        thread(name = "onyx-push-frame") {
            val images = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.let { poster ->
                val card = NoticeCard(context)
                mapOf(
                    "icon" to card.icon(poster).encoded(Bitmap.CompressFormat.PNG),
                    "picture" to card.draw(poster).encoded(Bitmap.CompressFormat.JPEG),
                )
            }
            handler.post { result.success(images) }
        }
    }

    private fun Bitmap.encoded(format: Bitmap.CompressFormat): ByteArray =
        ByteArrayOutputStream().also { compress(format, 90, it) }.toByteArray()

    /**
     * Le distributeur embarqué n'est annoncé que si les services Google sont là.
     * Un distributeur UnifiedPush installé à côté (ntfy…) n'est pas pris : les
     * serveurs n'envoient qu'aux adresses qu'ils connaissent.
     */
    private fun googleServices() = context.packageName in UnifiedPush.getDistributors(context)

    private fun subscribe(call: MethodCall, result: MethodChannel.Result) {
        val account = call.text("account")
        val vapid = call.text("vapid")
        val known = store.account(account)
        // Un autre serveur, ou le même avec une base neuve : l'ancienne adresse
        // n'accepte que l'ancienne clé.
        if (known != null && known.vapid != vapid) UnifiedPush.unregister(context, account)
        store.configure(
            account, vapid, call.argument<List<String>>("kinds").orEmpty().toSet(), call.argument("bodyPattern"),
        )
        val request = Waiting(store, result, phone(vapid))
        waiting.put(account, request)?.result?.error("superseded", null, null)
        handler.postDelayed({ if (waiting[account] === request) settle(account, "timeout") }, TIMEOUT_MS)
        try {
            UnifiedPush.saveDistributor(context, context.packageName)
            UnifiedPush.register(context, instance = account, vapid = vapid)
        } catch (error: UnifiedPush.VapidNotValidException) {
            settle(account, "bad_key")
        }
    }

    /**
     * Le nom de ce téléphone, le même pour tous ses comptes d'un serveur. Brouillé
     * avec la clé du serveur : deux serveurs ne peuvent pas le rapprocher. Il ne
     * passe pas à un autre téléphone avec la sauvegarde. Vide : inconnu.
     */
    @SuppressLint("HardwareIds")
    private fun phone(vapid: String): String {
        val id = Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
        if (id.isNullOrEmpty()) return ""
        val digest = MessageDigest.getInstance("SHA-256").digest("$id|$vapid".toByteArray())
        return Base64.encodeToString(digest, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
    }

    private fun MethodCall.text(name: String): String = requireNotNull(argument<String>(name)) { name }

    private class Waiting(val store: PushStore, val result: MethodChannel.Result, val phone: String)

    companion object {
        private const val TIMEOUT_MS = 20_000L
        private val handler = Handler(Looper.getMainLooper())

        /** Les abonnements dont l'app attend l'adresse. Lu et écrit sur le fil principal. */
        private val waiting = HashMap<String, Waiting>()

        /** Rend l'adresse du compte à l'app si elle l'attend, ou [error]. */
        fun settle(account: String, error: String?) {
            handler.post {
                val request = waiting.remove(account) ?: return@post
                val endpoint = request.store.account(account)?.endpoint
                if (error != null || endpoint == null) {
                    request.result.error(error ?: "no_endpoint", null, null)
                } else {
                    request.result.success(
                        mapOf(
                            "url" to endpoint.url,
                            "p256dh" to endpoint.p256dh,
                            "auth" to endpoint.auth,
                            "phone" to request.phone,
                        ),
                    )
                }
            }
        }
    }
}
