package com.projectplayer.onyx_push

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Log
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * L'affiche d'une notification, gardée sur le téléphone (`PushPoster.swift` sur
 * iPhone).
 *
 * Une demande s'annonce une dizaine de fois avec la même image. Retéléchargée à
 * chaque étape, elle manquait dès que le réseau traînait, et la carte dépliée
 * repassait par le texte seul avant de la retrouver.
 */
internal class PosterCache(context: Context) {
    private val folder = File(context.cacheDir, "push_posters")

    /** Celle déjà sur le téléphone, sans toucher au réseau. */
    fun saved(url: String): Bitmap? {
        val file = file(url)
        return if (file.exists()) BitmapFactory.decodeFile(file.path) else null
    }

    /** Null quand ni le téléphone ni le réseau ne l'ont. Bloque. */
    fun load(url: String): Bitmap? {
        saved(url)?.let { return it }
        repeat(ATTEMPTS) { attempt ->
            // Le téléphone sort de veille : la première connexion peut tomber.
            if (attempt > 0) Thread.sleep(PAUSE)
            val bytes = download(url) ?: return@repeat
            val poster = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
            save(bytes, file(url))
            return poster
        }
        return null
    }

    private fun file(url: String) = File(folder, Integer.toHexString(fnv1a(url)))

    private fun download(url: String): ByteArray? = try {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 4_000
        connection.readTimeout = 6_000
        try {
            connection.inputStream.use { it.readAtMost(MAX_POSTER) }
        } finally {
            connection.disconnect()
        }
    } catch (error: Exception) {
        // La notification est déjà là, sans affiche.
        Log.d("OnyxPush", "affiche non chargée (${error.javaClass.simpleName})")
        null
    }

    /** Un disque plein ne prive pas de l'affiche, seulement de sa copie. */
    private fun save(bytes: ByteArray, file: File) {
        try {
            folder.mkdirs()
            // Écrite à côté puis renommée : jamais une moitié d'image.
            val part = File.createTempFile("poster", null, folder)
            part.writeBytes(bytes)
            if (!part.renameTo(file)) part.delete()
            val old = System.currentTimeMillis() - KEEP
            folder.listFiles()?.filter { it.lastModified() < old }?.forEach { it.delete() }
        } catch (error: IOException) {
            Log.d("OnyxPush", "affiche non gardée (${error.javaClass.simpleName})")
        }
    }

    /** Null au-delà de [limit]. */
    private fun InputStream.readAtMost(limit: Int): ByteArray? {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(16 shl 10)
        while (true) {
            val read = read(buffer)
            if (read < 0) return out.toByteArray()
            out.write(buffer, 0, read)
            if (out.size() > limit) return null
        }
    }

    private companion object {
        const val ATTEMPTS = 2
        const val PAUSE = 500L
        const val MAX_POSTER = 2 shl 20
        const val KEEP = 30L * 24 * 3600 * 1000
    }
}
