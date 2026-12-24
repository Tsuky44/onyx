package com.projectplayer.onyx_push

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.unifiedpush.android.connector.UnifiedPush

/** Le canal `onyx/push` : abonner et désabonner les comptes de l'appareil. */
class OnyxPushPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private lateinit var store: PushStore

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        store = PushStore(context)
        channel = MethodChannel(binding.binaryMessenger, "onyx/push")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // S'abonner pour des messages que le système cacherait ferait passer
            // l'app, aux yeux de Google, pour une qui réveille le téléphone en vain.
            "isAvailable" -> result.success(googleServices() && PushNotifier(context).allowed())
            "ensureChannel" -> {
                PushNotifier(context).ensureChannel(
                    call.text("id"), call.text("name"), call.text("description"),
                )
                result.success(null)
            }
            "subscribe" -> subscribe(call, result)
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
            "accounts" -> result.success(store.accounts().toList())
            "announced" -> result.success(store.announced(call.text("account")))
            else -> result.notImplemented()
        }
    }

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
        val request = Waiting(store, result)
        waiting.put(account, request)?.result?.error("superseded", null, null)
        handler.postDelayed({ if (waiting[account] === request) settle(account, "timeout") }, TIMEOUT_MS)
        try {
            UnifiedPush.saveDistributor(context, context.packageName)
            UnifiedPush.register(context, instance = account, vapid = vapid)
        } catch (error: UnifiedPush.VapidNotValidException) {
            settle(account, "bad_key")
        }
    }

    private fun MethodCall.text(name: String): String = requireNotNull(argument<String>(name)) { name }

    private class Waiting(val store: PushStore, val result: MethodChannel.Result)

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
                        mapOf("url" to endpoint.url, "p256dh" to endpoint.p256dh, "auth" to endpoint.auth),
                    )
                }
            }
        }
    }
}
