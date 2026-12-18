package com.projectplayer.onyx_player_android

import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecInfo
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector

/// Le DTS est toujours décodé par le FFmpeg de NextLib : ni passthrough, ni
/// décodeur MediaCodec.
///
/// **La panne.** Sur Fire TV, un MKV en DTS-HD MA se lisait sans le moindre
/// son, sans erreur, alors que Windows (mpv) le lisait. ExoPlayer laisse passer
/// le DTS en passthrough dès que la sortie déclare le DTS cœur, et il y envoie
/// la trame entière — cœur **et** extension HD : le Matroska étiquette `A_DTS`
/// une piste DTS-HD MA comme une piste DTS simple, et `AudioCapabilities` se
/// rabat de toute façon du DTS-HD vers le DTS cœur (« un récepteur DTS lit le
/// DTS-HD »). Le boîtier, ou ce qu'il y a derrière son HDMI, avale le flux et
/// ne rend rien. Ce que la sortie *déclare* n'est pas ce qu'elle *joue* : un
/// Fire TV annonce ses formats d'après son réglage « Son surround », pas
/// d'après le téléviseur. Les décodeurs DTS des puces sont du même tonneau :
/// présents dans `MediaCodecList`, pas toujours capables de l'extension HD.
///
/// **Le choix.** FFmpeg (`dca`) décode le DTS cœur et le DTS-HD MA, extension
/// sans perte comprise : la sortie reçoit du PCM, le seul format que toutes
/// lisent. Rien n'est perdu sur un téléviseur ou une barre de son ; derrière un
/// ampli, le 5.1 ou le 7.1 arrive en PCM multicanal, bit pour bit ce que l'ampli
/// aurait décodé. Seuls les objets DTS:X se réduisent à leur lit de canaux —
/// le prix d'un son certain, payé par une minorité d'installations.
///
/// Les autres formats ne changent pas : Dolby (dont l'Atmos en passthrough) et
/// TrueHD gardent le passthrough et les décodeurs de la puce.
internal object DtsThroughFfmpeg {

    /// Ce que le démuxeur peut annoncer pour une piste DTS que le FFmpeg de
    /// NextLib sait décoder (sa table d'association ne connaît que ces deux).
    /// Le DTS Express d'un Matroska arrive en `audio/vnd.dts`, donc ici aussi.
    private val DTS_MIME_TYPES = setOf(MimeTypes.AUDIO_DTS, MimeTypes.AUDIO_DTS_HD)

    fun isDts(mimeType: String?): Boolean = mimeType in DTS_MIME_TYPES

    /// Les décodeurs de la puce, sauf pour le DTS : `MediaCodecAudioRenderer`
    /// n'en trouve alors aucun et cède la piste au rendu FFmpeg qui le suit.
    fun codecSelector(
        delegate: MediaCodecSelector = MediaCodecSelector.DEFAULT,
    ): MediaCodecSelector = MediaCodecSelector { mimeType, secure, tunneling ->
        if (isDts(mimeType)) {
            emptyList<MediaCodecInfo>()
        } else {
            delegate.getDecoderInfos(mimeType, secure, tunneling)
        }
    }

    /// Le puits audio, qui refuse de recevoir du DTS compressé. Le rendu FFmpeg
    /// ne lui présente que du PCM et n'est pas concerné.
    fun refusingPassthrough(sink: AudioSink): AudioSink = object : ForwardingAudioSink(sink) {
        override fun supportsFormat(format: Format): Boolean =
            !isDts(format.sampleMimeType) && super.supportsFormat(format)

        override fun getFormatSupport(format: Format): Int =
            if (isDts(format.sampleMimeType)) {
                AudioSink.SINK_FORMAT_UNSUPPORTED
            } else {
                super.getFormatSupport(format)
            }
    }
}
