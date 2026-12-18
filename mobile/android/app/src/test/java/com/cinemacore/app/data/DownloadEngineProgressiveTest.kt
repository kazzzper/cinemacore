package com.cinemacore.app.data

import com.cinemacore.app.domain.DownloadStatus
import com.cinemacore.app.domain.DownloadTuning
import com.cinemacore.app.domain.ProgressivePlayback
import com.cinemacore.app.domain.StreamRendition
import com.cinemacore.app.domain.Subject
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.net.InetSocketAddress
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import okhttp3.OkHttpClient
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DownloadEngineProgressiveTest {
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

    private fun mediaBytes(total: Int): ByteArray {
        val ftyp = box("ftyp", 8)
        val moov = box("moov", 100)
        val mdatSize = total - ftyp.size - moov.size
        val mdat = box("mdat", mdatSize - 8)
        val bytes = ByteArray(total)
        ftyp.copyInto(bytes, 0)
        moov.copyInto(bytes, ftyp.size)
        mdat.copyInto(bytes, ftyp.size + moov.size)
        for (index in ftyp.size + moov.size + 8 until total) {
            bytes[index] = (index % 251).toByte()
        }
        return bytes
    }

    @Test
    fun `segmented download exposes a ready part before later ranges finish`() {
        val total = 3 * 1024 * 1024
        val media = mediaBytes(total)
        val release = CountDownLatch(1)
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.executor = Executors.newFixedThreadPool(8)
        server.createContext("/movie.mp4") { exchange ->
            serve(exchange, media, release)
        }
        server.start()
        val directory = Files.createTempDirectory("cinemacore-progressive-download").toFile()
        val engine = DownloadEngine(directory, OkHttpClient())
        try {
            engine.configure(DownloadTuning(maxConcurrent = 1, connectionsPerFile = 3))
            engine.start()
            val url = "http://127.0.0.1:${server.address.port}/movie.mp4"
            val results = kotlinx.coroutines.runBlocking {
                engine.enqueue(
                    listOf(
                        DownloadRequest(
                            subject = Subject(id = "movie-1", title = "Progressive"),
                            season = null,
                            episode = null,
                            episodeTitle = null,
                            stream = StreamRendition(quality = "1080p", url = url),
                        ),
                    ),
                )
            }
            assertTrue(results.single().added)

            val item = waitFor(5_000) {
                engine.items.value.firstOrNull()?.takeIf { current ->
                    current.status == DownloadStatus.DOWNLOADING &&
                        ProgressivePlayback.isReady(engine.partFileFor(current))
                }
            }
            val part = engine.partFileFor(item)
            assertTrue("part should be readable while downloading", part.length() in 1 until total.toLong())
            assertTrue(ProgressivePlayback.isReady(part))

            release.countDown()
            val finished = waitFor(5_000) {
                engine.items.value.firstOrNull()?.takeIf { it.status == DownloadStatus.COMPLETED }
            }
            val finalFile = engine.fileFor(finished)
            assertTrue(finalFile.isFile)
            assertEquals(total.toLong(), finalFile.length())
            assertArrayEquals(media, finalFile.readBytes())
        } finally {
            release.countDown()
            kotlinx.coroutines.runBlocking { engine.pauseAll() }
            server.stop(0)
            directory.deleteRecursively()
        }
    }

    private fun serve(exchange: HttpExchange, media: ByteArray, release: CountDownLatch) {
        val range = exchange.requestHeaders.getFirst("Range")
        val match = range?.removePrefix("bytes=")?.split("-")
        val start = match?.getOrNull(0)?.toIntOrNull() ?: 0
        val end = match?.getOrNull(1)?.toIntOrNull()?.takeIf { it >= 0 }
            ?: (media.size - 1)
        if (start > 0) release.await(5, TimeUnit.SECONDS)
        val length = end - start + 1
        exchange.responseHeaders.add("Content-Type", "video/mp4")
        exchange.responseHeaders.add("Content-Range", "bytes $start-$end/${media.size}")
        exchange.sendResponseHeaders(206, length.toLong())
        exchange.responseBody.use { output ->
            output.write(media, start, length)
        }
    }

    private fun <T : Any> waitFor(timeoutMs: Long, condition: () -> T?): T {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            condition()?.let { return it }
            Thread.sleep(20)
        }
        throw AssertionError("Condition was not met within ${timeoutMs}ms")
    }
}
