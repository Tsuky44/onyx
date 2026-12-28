package com.projectplayer.onyx_player_android

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import java.io.IOException
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

/// Le début du prochain épisode, téléchargé pendant le générique du précédent.
///
/// Des octets, pas un second lecteur : beaucoup de téléviseurs n'ont qu'un
/// décodeur 4K, et une seconde sortie audio en passthrough peut couper celle
/// qui joue. Rien n'est décodé ici ; ExoPlayer trouve en mémoire l'en-tête,
/// l'index (`Cues`, souvent en fin de fichier) et les premières secondes, puis
/// continue sur le réseau à l'octet près.
///
/// Une seule adresse à la fois, bornée en octets, et le remplissage s'arrête
/// dès que le tas Java n'a plus de marge : le film en cours passe avant.
internal class HeadPreload(
    private val client: () -> OkHttpClient,
    private val hasRoom: () -> Boolean = ::heapHasRoom,
) {
    private var current: PreloadedFile? = null

    @Synchronized
    fun start(url: String, headBytes: Long) {
        if (current?.url == url) return
        current?.stopLoading()
        current = PreloadedFile(url).also { load(it, headBytes) }
    }

    /// Oublie [url]. Une lecture en cours garde ce qu'elle tient déjà.
    @Synchronized
    fun clear(url: String?) {
        val file = current ?: return
        if (file.url != url) return
        file.stopLoading()
        current = null
    }

    /// Ce qu'on a de [url] à [position], ou null s'il faut passer par le
    /// réseau. Le lecteur prend alors la main : ce qui n'est pas encore arrivé
    /// viendra par sa propre connexion, sans être téléchargé deux fois.
    @Synchronized
    fun readAt(
        url: String,
        position: Long,
        limit: Long?,
        openNetwork: (Long, Long) -> Unit,
        readNetwork: (ByteArray, Int, Int) -> Int,
    ): PreloadedRead? {
        val file = current?.takeIf { it.url == url } ?: return null
        file.stopLoading()
        val segment = file.segmentAt(position) ?: return null
        return PreloadedRead(file, segment, position, limit, openNetwork, readNetwork)
    }

    fun wrap(upstream: DataSource.Factory): DataSource.Factory =
        DataSource.Factory { PreloadedDataSource(this, upstream.createDataSource()) }

    private fun load(file: PreloadedFile, headBytes: Long) {
        fetch(file, "bytes=0-${headBytes - 1}", 0) { total ->
            val tailStart = maxOf(headBytes, total - TAIL_BYTES)
            if (tailStart < total) fetch(file, "bytes=$tailStart-${total - 1}", tailStart) {}
        }
    }

    private fun fetch(
        file: PreloadedFile,
        range: String,
        start: Long,
        onTotal: (Long) -> Unit,
    ) {
        val request = try {
            Request.Builder().url(file.url).header("Range", range).build()
        } catch (_: IllegalArgumentException) {
            return // Pas une adresse HTTP(S) : un fichier local n'attend rien.
        }
        val call = client().newCall(request)
        if (!file.track(call)) return
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                // Rien à rattraper : le lecteur ouvrira le fichier par le réseau.
            }

            override fun onResponse(call: Call, response: Response) {
                response.use { keep(it) }
            }

            private fun keep(it: Response) {
                // Autre chose qu'une plage serait le fichier entier.
                val total = it.header("Content-Range")
                    ?.substringAfterLast('/')?.toLongOrNull()
                if (it.code != 206 || total == null) return
                file.total = total
                onTotal(total)
                val segment = file.addSegment(start)
                try {
                    val input = it.body?.byteStream() ?: return
                    while (hasRoom()) {
                        val chunk = ByteArray(CHUNK_BYTES)
                        var filled = 0
                        while (filled < chunk.size) {
                            val read = input.read(chunk, filled, chunk.size - filled)
                            if (read < 0) break
                            filled += read
                        }
                        if (filled > 0) segment.append(chunk, filled)
                        if (filled < chunk.size) break
                    }
                } catch (_: IOException) {
                    // Coupé en route, ou repris par le lecteur : les morceaux
                    // complets déjà rangés restent bons.
                }
            }
        })
    }

    companion object {
        private const val CHUNK_BYTES = 256 * 1024

        /// L'index d'un MKV, ou le `moov` d'un MP4 qui le range à la fin.
        private const val TAIL_BYTES = 2L * 1024 * 1024

        /// Ce qui doit rester libre pour le film en cours et l'interface.
        private const val HEAP_MARGIN_BYTES = 64L * 1024 * 1024

        val shared = HeadPreload({ PlayerHttp.client })

        private fun heapHasRoom(): Boolean {
            val runtime = Runtime.getRuntime()
            val used = runtime.totalMemory() - runtime.freeMemory()
            return runtime.maxMemory() - used > HEAP_MARGIN_BYTES
        }
    }
}

/// Ce qu'on a d'un fichier : son début, et sa fin.
internal class PreloadedFile(val url: String) {
    @Volatile
    var total: Long = -1

    private val segments = mutableListOf<PreloadedSegment>()
    private val calls = mutableListOf<Call>()
    private var stopped = false

    /// Faux si le chargement a été arrêté entre-temps.
    @Synchronized
    fun track(call: Call): Boolean {
        if (!stopped) calls.add(call)
        return !stopped
    }

    @Synchronized
    fun stopLoading() {
        stopped = true
        calls.forEach { it.cancel() }
        calls.clear()
    }

    @Synchronized
    fun addSegment(start: Long) = PreloadedSegment(start).also { segments.add(it) }

    @Synchronized
    fun segmentAt(position: Long): PreloadedSegment? =
        segments.firstOrNull { it.holds(position) }
}

/// Des octets contigus à partir de [start].
internal class PreloadedSegment(private val start: Long) {
    private val chunks = mutableListOf<ByteArray>()
    private var size = 0L

    /// Seul le dernier morceau peut être incomplet : tous les autres ont la
    /// même taille, ce qui rend la recherche immédiate.
    @Synchronized
    fun append(chunk: ByteArray, length: Int) {
        chunks.add(if (length == chunk.size) chunk else chunk.copyOf(length))
        size += length
    }

    @Synchronized
    fun holds(position: Long) = position >= start && position < start + size

    /// Copie ce qu'il a à [position] ; 0 quand il n'a plus rien.
    @Synchronized
    fun read(position: Long, into: ByteArray, offset: Int, length: Int): Int {
        if (!holds(position)) return 0
        val at = position - start
        val chunkSize = chunks.first().size
        val chunk = chunks[(at / chunkSize).toInt()]
        val from = (at % chunkSize).toInt()
        val count = minOf(length, chunk.size - from)
        chunk.copyInto(into, offset, from, from + count)
        return count
    }
}

/// Lit [file] à partir de [position] : la mémoire, puis le réseau à l'octet
/// suivant. Sans `DataSpec`, pour se vérifier hors d'un appareil.
internal class PreloadedRead(
    file: PreloadedFile,
    private val segment: PreloadedSegment,
    private var position: Long,
    limit: Long?,
    private val openNetwork: (position: Long, length: Long) -> Unit,
    private val readNetwork: (ByteArray, Int, Int) -> Int,
) {
    var remaining = minOf(limit ?: Long.MAX_VALUE, file.total - position)
        private set
    var onNetwork = false
        private set

    fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (onNetwork) return readNetwork(buffer, offset, length)
        if (length == 0) return 0
        if (remaining == 0L) return C.RESULT_END_OF_INPUT
        val wanted = minOf(length.toLong(), remaining).toInt()
        val count = segment.read(position, buffer, offset, wanted)
        if (count > 0) {
            position += count
            remaining -= count
            return count
        }
        // Avant l'ouverture : si elle échoue, il y a quand même à fermer.
        onNetwork = true
        openNetwork(position, remaining)
        return readNetwork(buffer, offset, length)
    }
}

/// Lit ce que [HeadPreload] a gardé, puis [upstream]. Pour toute autre
/// adresse, [upstream] et rien d'autre.
internal class PreloadedDataSource(
    private val preload: HeadPreload,
    private val upstream: DataSource,
) : DataSource {
    private var uri: Uri? = null
    private var held: PreloadedRead? = null

    override fun addTransferListener(transferListener: TransferListener) =
        upstream.addTransferListener(transferListener)

    override fun open(dataSpec: DataSpec): Long {
        val read = preload.readAt(
            dataSpec.uri.toString(),
            dataSpec.position,
            dataSpec.length.takeIf { it != C.LENGTH_UNSET.toLong() },
            openNetwork = { position, length ->
                upstream.open(dataSpec.subrange(position - dataSpec.position, length))
            },
            readNetwork = upstream::read,
        )
        held = read
        uri = dataSpec.uri
        return read?.remaining ?: upstream.open(dataSpec)
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int =
        held?.read(buffer, offset, length) ?: upstream.read(buffer, offset, length)

    private val onNetwork get() = held?.onNetwork ?: true

    override fun getUri(): Uri? = if (onNetwork) upstream.uri else uri

    override fun getResponseHeaders(): Map<String, List<String>> =
        if (onNetwork) upstream.responseHeaders else emptyMap()

    override fun close() {
        val network = onNetwork
        held = null
        uri = null
        if (network) upstream.close()
    }
}
