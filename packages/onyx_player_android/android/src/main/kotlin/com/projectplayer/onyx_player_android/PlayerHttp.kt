package com.projectplayer.onyx_player_android

import android.content.Context
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import java.util.concurrent.TimeUnit
import okhttp3.OkHttpClient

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
    /// (`file://` d'un téléchargement, `content://`) comme avant.
    fun dataSourceFactory(context: Context): DataSource.Factory =
        DefaultDataSource.Factory(context, httpFactory())
}
