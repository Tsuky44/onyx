package com.projectplayer.onyx_player_android

import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import org.mockito.Mockito.any
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/// Le DTS se décode dans l'app, jamais ailleurs.
///
/// Un Fire TV qui recevait du DTS-HD MA en passthrough lisait l'image sans le
/// son, sans erreur ; le téléphone, qui le décode avec FFmpeg, le jouait. Si
/// l'un de ces tests casse, la piste DTS repart vers la sortie HDMI ou vers un
/// décodeur de la puce, et le film redevient muet sur ces boîtiers.
class DtsThroughFfmpegTest {

    private fun format(mime: String): Format =
        Format.Builder().setSampleMimeType(mime).build()

    private fun acceptingEverything(): AudioSink = mock(AudioSink::class.java).also {
        `when`(it.supportsFormat(any())).thenReturn(true)
        `when`(it.getFormatSupport(any())).thenReturn(AudioSink.SINK_FORMAT_SUPPORTED_DIRECTLY)
    }

    @Test
    fun `le DTS ne traverse jamais la sortie, meme declare`() {
        val sink = DtsThroughFfmpeg.refusingPassthrough(acceptingEverything())
        for (mime in listOf(MimeTypes.AUDIO_DTS, MimeTypes.AUDIO_DTS_HD)) {
            assertFalse(sink.supportsFormat(format(mime)), mime)
            assertEquals(AudioSink.SINK_FORMAT_UNSUPPORTED, sink.getFormatSupport(format(mime)), mime)
        }
    }

    @Test
    fun `le Dolby et le PCM gardent ce que la sortie declare`() {
        val sink = DtsThroughFfmpeg.refusingPassthrough(acceptingEverything())
        for (mime in listOf(MimeTypes.AUDIO_E_AC3_JOC, MimeTypes.AUDIO_TRUEHD, MimeTypes.AUDIO_RAW)) {
            assertTrue(sink.supportsFormat(format(mime)), mime)
            assertEquals(AudioSink.SINK_FORMAT_SUPPORTED_DIRECTLY, sink.getFormatSupport(format(mime)), mime)
        }
    }

    @Test
    fun `aucun decodeur de la puce pour le DTS, les autres inchanges`() {
        val asked = mutableListOf<String>()
        val selector = DtsThroughFfmpeg.codecSelector(
            MediaCodecSelector { mime, _, _ ->
                asked += mime
                emptyList()
            },
        )
        assertTrue(selector.getDecoderInfos(MimeTypes.AUDIO_DTS_HD, false, false).isEmpty())
        assertTrue(selector.getDecoderInfos(MimeTypes.AUDIO_DTS, false, false).isEmpty())
        selector.getDecoderInfos(MimeTypes.AUDIO_AC3, false, false)
        selector.getDecoderInfos(MimeTypes.VIDEO_H265, false, false)
        assertEquals(listOf(MimeTypes.AUDIO_AC3, MimeTypes.VIDEO_H265), asked)
    }
}
