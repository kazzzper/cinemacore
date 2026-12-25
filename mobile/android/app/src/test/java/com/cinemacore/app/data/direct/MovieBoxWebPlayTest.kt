package com.cinemacore.app.data.direct

import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MovieBoxWebPlayTest {

    private val servers = mutableListOf<RawHttpTestServer>()

    @After
    fun tearDown() {
        servers.forEach { runCatching { it.close() } }
    }

    private fun server(handler: (String) -> String): RawHttpTestServer =
        RawHttpTestServer(handler).also { servers += it }

    @Test
    fun `raw http client sends literal 0xA0 in x-fetc-url`() = runBlocking {
        val server = server { """{"code":0,"data":{"streams":[]}}""" }
        val headers = listOf(
            RawHeader.text("Accept", "application/json"),
            RawHeader(
                "x-fetc-url",
                "h5sec".toByteArray(Charsets.US_ASCII) + byteArrayOf(0xA0.toByte()),
            ),
        )

        val response = RawHttpClient().get("${server.baseUrl}/probe?detailPath=dune-slug", headers)

        assertEquals(200, response.status)
        assertEquals("""{"code":0,"data":{"streams":[]}}""", response.body.decodeToString())
        val raw = server.rawRequest(0)
        val marker = "x-fetc-url: h5sec".toByteArray(Charsets.US_ASCII)
        val offset = raw.indexOfSubarray(marker)
        assertTrue("missing x-fetc-url header", offset >= 0)
        assertEquals(0xA0.toByte(), raw[offset + marker.size])
        assertEquals('\r'.code.toByte(), raw[offset + marker.size + 1])
        val wire = String(raw, Charsets.ISO_8859_1)
        assertFalse("UTF-8 NBSP leaked into header", wire.contains("h5sec\u00C2\u00A0"))
        assertTrue(wire.startsWith("GET /probe?detailPath=dune-slug HTTP/1.1\r\n"))
    }

    @Test
    fun `web detail and play resolve with the required referer and raw header`() = runBlocking {
        val server = server { path ->
            when (path) {
                "/wefeed-h5api-bff/detail" ->
                    """{"code":0,"data":{"subject":{"detailPath":"dune-slug"}}}"""
                "/wefeed-h5api-bff/subject/play" ->
                    """{"code":0,"data":{"streams":[
                        {"url":"https://cdn.test/movie-1080.mp4","resolutions":"1920x1080","duration":7200},
                        {"url":"https://cdn.test/short.mp4","resolutions":"1280x720","duration":23}
                    ]}}"""
                else -> """{"code":404}"""
            }
        }
        val session = MovieBoxSession(
            hosts = listOf("http://127.0.0.1:1"),
            http = OkHttpClient(),
            webDomains = listOf(server.baseUrl),
        )

        val detailPath = session.webDetailPath("9048868765454191080")
        assertEquals("dune-slug", detailPath)

        val streams = session.webPlayStreams(
            subjectId = "9048868765454191080",
            season = null,
            episode = null,
            detailPath = detailPath!!,
        )
        assertNotNull(streams)
        assertEquals(1, streams!!.size)
        assertEquals("https://cdn.test/movie-1080.mp4", streams[0].url)
        assertEquals("1080p", streams[0].quality)
        assertEquals("${server.baseUrl}/", streams[0].referer)

        val detailWire = server.requestText(0)
        assertTrue(detailWire.startsWith("GET /wefeed-h5api-bff/detail?subjectId=9048868765454191080 HTTP/1.1\r\n"))
        assertTrue(detailWire.contains("Referer: https://movieboxhd.net/\r\n"))
        assertRawHeader(server.rawRequest(0), "x-fetc-url", "h5sec")
        assertRawHeader(server.rawRequest(0), "x-fetch-thief", "everyday")

        val playWire = server.requestText(1)
        assertTrue(
            playWire.startsWith(
                "GET /wefeed-h5api-bff/subject/play?subjectId=9048868765454191080&se=0&ep=0&detailPath=dune-slug",
            ),
        )
        assertTrue(playWire.contains("Referer: https://movieboxhd.net/detail/dune-slug\r\n"))
        assertRawHeader(server.rawRequest(1), "x-fetc-url", "h5sec")
        assertRawHeader(server.rawRequest(1), "x-fetch-thief", "everyday")
    }

    @Test
    fun `tv play-info recovers full streams with tv identity and token`() = runBlocking {
        val server = server { path ->
            when {
                path.startsWith("/wefeed-tv-bff/user/visitor-login") ->
                    """{"code":0,"data":{"token":"tv-token"}}"""
                path.startsWith("/wefeed-tv-bff/subject/play-info/v2") ->
                    """{"code":0,"data":{"streams":[],"resources":[
                        {"url":"https://cdn.test/hp-s1e1-480.mp4","resolution":"480p","duration":3689,"codec":"h264","se":1,"ep":1},
                        {"url":"https://macdn.aoneroom.com/other/2026/10/10/80da52722ee7de7a4303290af6783424.mp4","resolution":"1080p","duration":3689,"codec":"h264","se":1,"ep":1}
                    ]}}"""
                else -> """{"code":404}"""
            }
        }
        val session = MovieBoxSession(
            hosts = listOf("http://127.0.0.1:1"),
            http = OkHttpClient(),
        )
        // A loopback host pool routes TV at the same stub.
        val tvSession = MovieBoxSession(
            hosts = listOf(server.baseUrl),
            http = OkHttpClient(),
        )

        val streams = tvSession.tvPlayStreams(
            subjectId = "5763815280346553160",
            season = 1,
            episode = 1,
        )
        assertNotNull(streams)
        assertEquals(1, streams!!.size)
        assertEquals("https://cdn.test/hp-s1e1-480.mp4", streams[0].url)
        assertEquals("480p", streams[0].quality)

        val loginWire = server.requestText(0)
        assertTrue(loginWire.startsWith("POST /wefeed-tv-bff/user/visitor-login"))
        assertTrue(loginWire.contains("User-Agent: com.community.mbox.tv/"))
        assertTrue(loginWire.contains("X-M-Version: 1.2.3.1113"))
        val playWire = server.requestText(1)
        assertTrue(
            playWire.startsWith(
                "GET /wefeed-tv-bff/subject/play-info/v2?subjectId=5763815280346553160&se=1&ep=1&vipLevel=1&isVip=true",
            ),
        )
        assertTrue(playWire.contains("Authorization: Bearer tv-token"))
    }

    @Test
    fun `tv quality labels append p to bare numbers`() {
        val session = MovieBoxSession(
            hosts = emptyList(),
            http = OkHttpClient(),
        )
        assertEquals("480p", session.tvQuality("480"))
        assertEquals("480p", session.tvQuality("480p"))
        assertEquals("Auto", session.tvQuality(" "))
        assertTrue(session.isAudioCodec("AAC"))
        assertFalse(session.isAudioCodec("h264"))
    }

    @Test
    fun `parseWebDetailPath rejects missing or malformed payloads`() {
        val session = MovieBoxSession(
            hosts = emptyList(),
            http = OkHttpClient(),
        )
        assertEquals(
            "slug",
            session.parseWebDetailPath("""{"data":{"subject":{"detailPath":"slug"}}}""".toByteArray()),
        )
        assertEquals(null, session.parseWebDetailPath("""{"data":{"subject":{}}}""".toByteArray()))
        assertEquals(null, session.parseWebDetailPath("""{"data":{}}""".toByteArray()))
        assertEquals(null, session.parseWebDetailPath("not json".toByteArray()))
    }

    private fun assertRawHeader(raw: ByteArray, name: String, value: String) {
        val marker = "$name: $value".toByteArray(Charsets.US_ASCII)
        val offset = raw.indexOfSubarray(marker)
        assertTrue("missing $name", offset >= 0)
        assertEquals(0xA0.toByte(), raw[offset + marker.size])
    }

    private fun ByteArray.indexOfSubarray(needle: ByteArray): Int {
        if (needle.isEmpty()) return 0
        outer@ for (i in 0..(size - needle.size)) {
            for (j in needle.indices) {
                if (this[i + j] != needle[j]) continue@outer
            }
            return i
        }
        return -1
    }

    private class RawHttpTestServer(
        private val handler: (String) -> String,
    ) : AutoCloseable {
        private val server = ServerSocket(0, 16, InetAddress.getByName("127.0.0.1"))
        private val executor = Executors.newCachedThreadPool()
        private val running = AtomicBoolean(true)
        private val requests = CopyOnWriteArrayList<ByteArray>()
        val baseUrl: String = "http://127.0.0.1:${server.localPort}"

        init {
            executor.submit {
                while (running.get()) {
                    val socket = try {
                        server.accept()
                    } catch (_: Exception) {
                        break
                    }
                    executor.submit {
                        runCatching {
                            socket.use { client ->
                                client.soTimeout = 5_000
                                val input = client.getInputStream()
                                val head = ByteArrayOutputStream()
                                var matched = 0
                                while (matched < 4) {
                                    val byte = input.read()
                                    if (byte == -1) break
                                    head.write(byte)
                                    matched = when {
                                        byte == '\r'.code && (matched == 0 || matched == 2) -> matched + 1
                                        byte == '\n'.code && (matched == 1 || matched == 3) -> matched + 1
                                        else -> 0
                                    }
                                }
                                val raw = head.toByteArray()
                                requests += raw
                                val path = String(raw, Charsets.ISO_8859_1)
                                    .lineSequence()
                                    .firstOrNull()
                                    ?.split(' ')
                                    ?.getOrNull(1)
                                    ?.substringBefore('?')
                                    .orEmpty()
                                val body = handler(path).toByteArray(Charsets.UTF_8)
                                val responseHead = "HTTP/1.1 200 OK\r\n" +
                                    "Content-Type: application/json\r\n" +
                                    "Content-Length: ${body.size}\r\n" +
                                    "Connection: close\r\n\r\n"
                                client.getOutputStream().apply {
                                    write(responseHead.toByteArray(Charsets.US_ASCII))
                                    write(body)
                                    flush()
                                }
                            }
                        }
                    }
                }
            }
        }

        fun rawRequest(index: Int): ByteArray = requests[index]

        fun requestText(index: Int): String =
            String(requests[index], Charsets.ISO_8859_1)

        override fun close() {
            running.set(false)
            runCatching { server.close() }
            executor.shutdownNow()
            executor.awaitTermination(1, TimeUnit.SECONDS)
        }
    }
}
