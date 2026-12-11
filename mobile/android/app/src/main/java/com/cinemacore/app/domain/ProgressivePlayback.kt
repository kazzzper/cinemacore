package com.cinemacore.app.domain

import java.io.File
import java.io.RandomAccessFile

/**
 * Readiness and growing reads for a `.part` file while a download fills it.
 *
 * ExoPlayer opens a file once and treats the length it sees as the end of the
 * media, so an in-progress file needs a reader that parks at the committed end
 * until the download catches up. `moov` must be inside the committed prefix:
 * without it the track layout is unknown, and no amount of waiting during
 * playback can repair that.
 */
object ProgressivePlayback {
    /** Top-level boxes are few; this bound keeps a hostile size from looping. */
    private const val MAX_BOXES = 64

    /**
     * End offset of the `moov` box, or `null` while it is not fully committed.
     *
     * Walks the top-level boxes from the start, which is the layout a faststart
     * file has. A file whose `moov` sits after `mdat` reads as not ready: that is
     * an honest "play the network copy" rather than a stalled player.
     */
    fun moovEnd(file: File): Long? = runCatching {
        RandomAccessFile(file, "r").use { raf ->
            val length = raf.length()
            var offset = 0L
            var boxes = 0
            while (offset + 8 <= length && boxes < MAX_BOXES) {
                raf.seek(offset)
                val size32 = readUInt32(raf)
                if (size32 < 0) return@use null
                val type = ByteArray(4).also { raf.readFully(it) }.toString(Charsets.ISO_8859_1)
                var header = 8L
                var size = size32
                if (size32 == 1L) {
                    size = raf.readLong()
                    header = 16
                } else if (size32 == 0L) {
                    // A size of zero means "to the end of the file", which a
                    // growing file has not reached yet.
                    size = length - offset
                }
                if (size < header) return@use null
                val end = offset + size
                // The box header can be committed before its payload is, so a
                // `moov` is only located once its last byte is on disk.
                if (type == "moov") return@use if (end <= length) end else null
                // A box that runs past the committed bytes may still be
                // arriving, so its successors are not readable yet.
                if (end <= offset || end > length) return@use null
                offset = end
                boxes++
            }
            null
        }
    }.getOrNull()

    /** Whether the file's metadata is complete enough for a player to open it. */
    fun isReady(file: File): Boolean {
        if (!file.isFile) return false
        val end = moovEnd(file) ?: return false
        return file.length() >= end
    }

    /** Unsigned 32-bit big-endian read; `-1` at end of file. */
    private fun readUInt32(raf: RandomAccessFile): Long {
        val b0 = raf.read()
        val b1 = raf.read()
        val b2 = raf.read()
        val b3 = raf.read()
        if (b0 < 0 || b1 < 0 || b2 < 0 || b3 < 0) return -1
        return (b0.toLong() shl 24) or
            (b1.toLong() shl 16) or
            (b2.toLong() shl 8) or
            b3.toLong()
    }
}

/**
 * Reads a file that is still being appended to.
 *
 * `read` returns what is committed now and parks at the committed end until the
 * download publishes more bytes — the equivalent of a range server that holds a
 * request open. `maxStarveMillis` bounds the park so a stalled download fails
 * over to the network copy instead of buffering forever.
 */
class GrowingFileReader(
    private val raf: RandomAccessFile,
    private val complete: () -> Boolean,
    private val maxStarveMillis: Long = 30_000,
    private val idleMillis: Long = 200,
    private val isCancelled: () -> Boolean = { false },
    private val pause: (Long) -> Unit = { Thread.sleep(it) },
) {
    private var starvedMillis = 0L

    /** Bytes read, or `-1` once the file will not grow any further. */
    fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        while (true) {
            if (isCancelled()) return -1
            val available = raf.length() - raf.filePointer
            if (available > 0) {
                starvedMillis = 0
                return raf.read(buffer, offset, minOf(length.toLong(), available).toInt())
            }
            // A completed file cannot grow: the engine has written everything it
            // ever will, and the caller has reached the end.
            if (complete()) return -1
            if (starvedMillis >= maxStarveMillis) return -1
            pause(idleMillis)
            starvedMillis += idleMillis
        }
    }
}
