package com.projectplayer.onyx_player_android

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/// Un lancement sans sous-titres n'ouvre le film qu'une fois.
class SubtitleReloadTest {

    @Test
    fun `couper des sous-titres absents ne rouvre pas le media`() {
        assertFalse(subtitleChangeReopens(hadExternal = false, vtt = null))
        assertFalse(subtitleChangeReopens(hadExternal = false, vtt = "  "))
    }

    @Test
    fun `retirer un sous-titre externe rouvre le media`() {
        assertTrue(subtitleChangeReopens(hadExternal = true, vtt = null))
    }

    @Test
    fun `poser ou remplacer un sous-titre externe rouvre le media`() {
        assertTrue(subtitleChangeReopens(hadExternal = false, vtt = "WEBVTT"))
        assertTrue(subtitleChangeReopens(hadExternal = true, vtt = "WEBVTT"))
    }
}
