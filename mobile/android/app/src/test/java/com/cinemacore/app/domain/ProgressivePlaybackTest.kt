package com.cinemacore.app.domain

import java.io.File
import java.io.RandomAccessFile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProgressivePlaybackTest {
    private fun box(type: String, payloadSize: Int): ByteArray {
        val size = 8 + payloadSize
        return ByteArray(size).apply {
            this[0] = (size ushr 24).toByte()
            this[1] = (size ushr 16).toByte()
            this[2] = (size ushr 8).toByte()
            this[3] = size.toByte()
            type.toByteArray(Charsets.ISO_8859_1).copyInto(this, 4)
        }
    }

    private fun tempFile(vararg chunks: ByteArray): File =
        File.createTempFile("cinemacore-progressive", ".mp4").apply {
            deleteOnExit()
            writeBytes(chunks.reduce { all, next -> all + next })
        }

    @Test
    fun `a committed moov marks the prefix ready`() {
        val file = tempFile(box("ftyp", 8), box("moov", 100))

        assertEquals(124L, ProgressivePlayback.moovEnd(file))
        assertTrue(ProgressivePlayback.isReady(file))
    }

    @Test
    fun `a moov that is still arriving is not ready`() {
        // The box header promises 100 bytes but only 32 are on disk.
        val file = tempFile(box("ftyp", 8), box("moov", 100).copyOf(40))

        assertNull(ProgressivePlayback.moovEnd(file))
        assertFalse(ProgressivePlayback.isReady(file))
    }

    @Test
    fun `a moov behind an unfinished mdat is not ready`() {
        val file = tempFile(box("ftyp", 8), box("mdat", 1_000).copyOf(32))

        assertNull(ProgressivePlayback.moovEnd(file))
        assertFalse(ProgressivePlayback.isReady(file))
    }

    @Test
    fun `a missing file is never ready`() {
        assertFalse(ProgressivePlayback.isReady(File("/nonexistent/cinemacore/never.mp4")))
    }

    @Test
    fun `a reader returns committed bytes and resumes as the file grows`() {
        val file = tempFile(byteArrayOf(1, 2, 3, 4))
        RandomAccessFile(file, "r").use { raf ->
            var complete = false
            val reader = GrowingFileReader(
                raf = raf,
                complete = { complete },
                maxStarveMillis = 0,
                idleMillis = 0,
                pause = {},
            )
            val buffer = ByteArray(8)

            // A caller asking for less than is committed gets only what it asked.
            assertEquals(2, reader.read(buffer, 0, 2))
            assertEquals(listOf<Byte>(1, 2), buffer.take(2))
            assertEquals(2, reader.read(buffer, 0, buffer.size))
            assertEquals(listOf<Byte>(3, 4), buffer.take(2))

            // The download publishes more bytes; the same reader keeps going.
            file.appendBytes(byteArrayOf(5, 6, 7, 8))
            assertEquals(4, reader.read(buffer, 0, buffer.size))
            assertEquals(listOf<Byte>(5, 6, 7, 8), buffer.take(4))

            complete = true
            assertEquals(-1, reader.read(buffer, 0, buffer.size))
        }
    }
}
