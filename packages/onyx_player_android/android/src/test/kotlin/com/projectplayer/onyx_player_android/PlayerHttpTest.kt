package com.projectplayer.onyx_player_android

import androidx.media3.datasource.okhttp.OkHttpDataSource
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertSame
import kotlin.test.assertTrue

/// Le gain tient au partage : un client par lecteur aurait un pool par
/// lecteur, et l'épisode suivant renégocierait sa connexion.
class PlayerHttpTest {

    @Test
    fun `tous les lecteurs partagent un seul client donc un seul pool`() {
        assertSame(PlayerHttp.client, PlayerHttp.client)
        assertSame(PlayerHttp.client.connectionPool, PlayerHttp.client.connectionPool)
    }

    @Test
    fun `le HTTP des lecteurs passe par OkHttp`() {
        assertTrue(PlayerHttp.httpFactory().createDataSource() is OkHttpDataSource)
    }

    @Test
    fun `une adresse qui n'est pas du HTTP ne part pas et ne fait rien tomber`() {
        assertFalse(PlayerHttp.warmUp("pas une adresse"))
        assertFalse(PlayerHttp.warmUp("file:///sdcard/film.mkv"))
    }

    @Test
    fun `les delais restent ceux de DefaultHttpDataSource`() {
        assertEquals(8_000, PlayerHttp.client.connectTimeoutMillis)
        assertEquals(8_000, PlayerHttp.client.readTimeoutMillis)
    }
}
