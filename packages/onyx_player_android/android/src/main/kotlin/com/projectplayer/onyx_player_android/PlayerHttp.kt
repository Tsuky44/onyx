package com.projectplayer.onyx_player_android

import android.content.Context
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import java.io.IOException
import java.util.concurrent.TimeUnit
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

/// Le réseau des lecteurs ExoPlayer : un seul client OkHttp pour tout le
/// processus.
///
/// **Pourquoi pas `DefaultHttpDataSource`.** Il ouvre une `HttpURLConnection`
/// par lecture de plage et la ferme (`disconnect()`) à chaque saut. Or ouvrir
/// un Matroska en saute plusieurs : l'en-tête au début du fichier, l'index
/// (`Cues`) souvent à la fin, puis le point de reprise. Chaque saut coûtait
/// une connexion neuve, TLS compris derrière le reverse proxy : environ 80 ms
/// mesurées vers le serveur public (TCP 57 ms, TLS 25 ms), payées en série
/// avant la première image.
///
/// **Ce que change le client partagé.** Le reverse proxy négocie HTTP/2 :
/// OkHttp y fait passer chaque plage comme un flux de la même connexion, et
/// abandonner une plage n'annule que son flux. Le pool appartient au
/// processus, pas au lecteur : l'épisode suivant, et la session HLS d'un
/// changement de qualité, retrouvent la connexion déjà ouverte. En HTTP/1.1
/// (serveur local en clair), rien n'est perdu par rapport à avant.
internal object PlayerHttp {
    /// Les délais de `DefaultHttpDataSource`, pour ne rien changer au
    /// comportement d'un serveur lent ou injoignable.
    const val TIMEOUT_MS = 8_000L

    val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(TIMEOUT_MS, TimeUnit.MILLISECONDS)
            .readTimeout(TIMEOUT_MS, TimeUnit.MILLISECONDS)
            .build()
    }

    /// Le HTTP seul, sur le client partagé.
    fun httpFactory(): HttpDataSource.Factory = OkHttpDataSource.Factory(client)

    /// Ce que lit ExoPlayer : le HTTP ci-dessus, et les schémas locaux
    /// (`file://` d'un téléchargement, `content://`) comme avant. Le début d'un
    /// épisode préchargé vient de la mémoire (voir [HeadPreload]).
    fun dataSourceFactory(context: Context): DataSource.Factory =
        HeadPreload.shared.wrap(DefaultDataSource.Factory(context, httpFactory()))

    /// Ouvre la connexion vers le serveur de [url] sans rien attendre : la
    /// requête part sur un fil d'OkHttp, sa réponse est jetée, et la
    /// connexion reste dans le pool pour la première plage du film. Faux si
    /// [url] n'est pas une adresse HTTP(S), et rien n'est envoyé.
    fun warmUp(url: String): Boolean {
        val target = url.toHttpUrlOrNull() ?: return false
        client.newCall(Request.Builder().url(target).build()).enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                // Rien à rattraper : ExoPlayer ouvrira sa propre connexion,
                // comme avant ce préchauffage.
            }

            override fun onResponse(call: Call, response: Response) {
                // Lue jusqu'au bout et fermée : la connexion retourne au pool.
                response.use { it.body?.bytes() }
            }
        })
        return true
    }
}
