package com.projectplayer.onyx_player_android

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/// La reprise part de l'image clé tant qu'aucune image n'a été montrée, comme
/// sous mpv, et redevient précise ensuite.
class KeyframeStartTest {

    @Test
    fun `une reprise recale sur l'image cle une fois les pistes connues`() {
        val start = KeyframeStart()
        start.arm(1_375_000)
        assertNull(start.take(tracksKnown = false, seekable = true))
        assertEquals(1_375_000, start.take(tracksKnown = true, seekable = true))
        // Une seule fois : les changements de pistes suivants n'y touchent pas.
        assertNull(start.take(tracksKnown = true, seekable = true))
    }

    @Test
    fun `un depart au debut n'a rien a recaler`() {
        val start = KeyframeStart()
        start.arm(0)
        assertNull(start.take(tracksKnown = true, seekable = true))
    }

    @Test
    fun `apres la premiere image la reprise tombe a la seconde pres`() {
        // Le retour du transcodage rouvre le fichier à la position exacte.
        val start = KeyframeStart()
        start.notePictureShown()
        start.arm(1_375_000)
        assertNull(start.take(tracksKnown = true, seekable = true))
    }

    @Test
    fun `un saut demande pendant le chargement l'emporte`() {
        val start = KeyframeStart()
        start.arm(1_375_000)
        start.cancel()
        assertNull(start.take(tracksKnown = true, seekable = true))
    }

    @Test
    fun `un media sans index n'est pas ramene a zero`() {
        val start = KeyframeStart()
        start.arm(1_375_000)
        assertNull(start.take(tracksKnown = true, seekable = false))
    }
}
