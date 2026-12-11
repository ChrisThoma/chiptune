package dev.individuation.chiptune.platform

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import dev.individuation.chiptune.core.model.SongDecodeException
import dev.individuation.chiptune.core.studio.Studio
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update

/** Reads a picked, opened or shared song file, applying the name rule and the size cap. */
object SongImporter {
    /** Imports [uri] into [studio]; every failure lands in `studio.importError`. */
    fun import(context: Context, studio: Studio, uri: Uri) {
        studio.importSong { readSong(context.contentResolver, uri, checkName = true) }
    }

    /** The bytes of [uri]. Songs are a few kilobytes, so this reads on the
     * caller's thread, but never more than [SongFileAcceptance.MAX_BYTES]. */
    fun readSong(resolver: ContentResolver, uri: Uri, checkName: Boolean): ByteArray {
        var name: String? = null
        var size = -1L
        try {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val s = c.getColumnIndex(OpenableColumns.SIZE)
                    if (n >= 0 && !c.isNull(n)) name = c.getString(n)
                    if (s >= 0 && !c.isNull(s)) size = c.getLong(s)
                }
            }
        } catch (e: SecurityException) {
            throw e
        } catch (e: RuntimeException) {
            // Providers without OpenableColumns: fall back to the type and a bounded read.
        }
        if (name == null && uri.scheme == "file") name = uri.lastPathSegment
        if (checkName && !SongFileAcceptance.accepts(name, resolver.getType(uri))) {
            throw SongDecodeException("not a song file")
        }
        if (size >= 0 && !SongFileAcceptance.fitsSizeCap(size)) throw SongDecodeException("file too large")
        val stream = resolver.openInputStream(uri) ?: throw IOException("no stream")
        stream.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(16 * 1024)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                out.write(buffer, 0, n)
                if (!SongFileAcceptance.fitsSizeCap(out.size().toLong())) throw SongDecodeException("file too large")
            }
            return out.toByteArray()
        }
    }
}

/** Song URIs that arrived (VIEW/SEND) and wait for the Studio, as iOS's `pendingImport`.
 * Every activity's root watches this app-wide queue, and during a relaunch two
 * activities are alive at once, so a file is imported only by whoever
 * [consume]s it first, and a second file arriving early waits its turn.
 *
 * Each offer is its own [Entry], numbered in arrival order, so the same file
 * sent twice is two different heads: taking the first changes [pending], and
 * AppRoot's effect keyed on it runs again for the second (and everything
 * queued behind it) instead of stalling. */
class IncomingImports<T : Any> {
    /** One delivery of [value]; [seq] tells two deliveries of the same file apart. */
    data class Entry<T : Any>(val seq: Long, val value: T)

    private val queue = MutableStateFlow<List<Entry<T>>>(emptyList())
    private val nextSeq = AtomicLong()

    /** The delivery to import next, if any. */
    val pending: Flow<Entry<T>?> = queue.map { it.firstOrNull() }.distinctUntilChanged()

    /** The delivery to import next, if any, right now. */
    fun peek(): Entry<T>? = queue.value.firstOrNull()

    fun offer(uri: T) {
        val entry = Entry(nextSeq.getAndIncrement(), uri)
        queue.update { it + entry }
    }

    /** True for exactly one caller per offered delivery: that caller imports it. */
    fun consume(entry: Entry<T>): Boolean {
        while (true) {
            val current = queue.value
            if (current.firstOrNull() != entry) return false
            if (queue.compareAndSet(current, current.drop(1))) return true
        }
    }
}
