package com.projectplayer.onyx_player_android

import androidx.media3.common.C
import java.util.Collections
import java.util.concurrent.AbstractExecutorService
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import okhttp3.Dispatcher
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody

/// Le film lu à travers la mémoire puis le réseau doit être le fichier, à
/// l'octet près : un octet de travers et l'épisode suivant ne s'ouvre pas.
class HeadPreloadTest {
    private val url = "http://onyx.test/stream?media_id=2&ticket=t"
    private val file = ByteArray(6_000_000) { (it * 31 + it / 977).toByte() }
    private val requested = Collections.synchronizedList(mutableListOf<String?>())

    /// Un serveur sans réseau, qui répond sur le fil de l'appelant.
    private fun client(ranges: Boolean = true) = OkHttpClient.Builder()
        .dispatcher(Dispatcher(SameThread()))
        .addInterceptor { chain ->
            val range = chain.request().header("Range")
            requested.add(range)
            val answer = Response.Builder().request(chain.request())
                .protocol(Protocol.HTTP_1_1).message("ok")
            if (!ranges) {
                return@addInterceptor answer.code(200).body(file.toResponseBody()).build()
            }
            val (from, to) = range!!.removePrefix("bytes=").split("-").map { it.toInt() }
            val end = minOf(to, file.size - 1)
            answer.code(206).header("Content-Range", "bytes $from-$end/${file.size}")
                .body(file.copyOfRange(from, end + 1).toResponseBody()).build()
        }.build()

    private class SameThread : AbstractExecutorService() {
        override fun execute(command: Runnable) = command.run()
        override fun shutdown() = Unit
        override fun shutdownNow() = emptyList<Runnable>()
        override fun isShutdown() = false
        override fun isTerminated() = false
        override fun awaitTermination(timeout: Long, unit: TimeUnit) = true
    }

    /// Le réseau du lecteur, et où il a dû s'ouvrir.
    private inner class Network {
        val opened = mutableListOf<Long>()
        private var at = 0

        fun open(position: Long) {
            opened.add(position)
            at = position.toInt()
        }

        fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            if (at >= file.size) return C.RESULT_END_OF_INPUT
            val count = minOf(length, file.size - at)
            file.copyInto(buffer, offset, at, at + count)
            at += count
            return count
        }
    }

    private fun preloaded(ranges: Boolean = true, room: Boolean = true) =
        HeadPreload({ client(ranges) }, hasRoom = { room })
            .also { it.start(url, 1_000_000) }

    private fun HeadPreload.at(
        position: Long,
        network: Network = Network(),
        address: String = url,
        limit: Long? = null,
    ) = readAt(address, position, limit, { from, _ -> network.open(from) }, network::read)

    private fun readAll(source: PreloadedRead): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(70_001)
        while (true) {
            val count = source.read(buffer, 0, buffer.size)
            if (count == C.RESULT_END_OF_INPUT) return out.toByteArray()
            out.write(buffer, 0, count)
        }
    }

    @Test
    fun `le debut vient de la memoire et la suite du reseau sans trou`() {
        val network = Network()
        val read = assertNotNull(preloaded().at(0, network))
        assertEquals(file.size.toLong(), read.remaining)
        assertContentEquals(file, readAll(read))
        assertEquals(listOf(1_000_000L), network.opened)
    }

    @Test
    fun `l'index en fin de fichier ne touche pas le reseau`() {
        val network = Network()
        val read = assertNotNull(preloaded().at(5_500_123, network))
        assertContentEquals(file.copyOfRange(5_500_123, file.size), readAll(read))
        assertTrue(network.opened.isEmpty())
    }

    @Test
    fun `une plage bornee s'arrete a sa borne`() {
        val read = assertNotNull(preloaded().at(10, limit = 300_000))
        assertContentEquals(file.copyOfRange(10, 300_010), readAll(read))
    }

    @Test
    fun `ce qui n'est pas garde passe par le reseau`() {
        assertNull(preloaded().at(2_000_000))
        assertNull(preloaded().at(0, address = "http://onyx.test/autre"))
    }

    @Test
    fun `sans marge en memoire rien n'est garde`() {
        assertNull(preloaded(room = false).at(0))
    }

    @Test
    fun `un serveur sans plages ne fait pas avaler le fichier entier`() {
        assertNull(preloaded(ranges = false).at(0))
        assertEquals(1, requested.size)
    }

    @Test
    fun `une adresse oubliee ne sert plus`() {
        val preload = preloaded()
        preload.clear(url)
        assertNull(preload.at(0))
    }
}
