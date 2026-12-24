package com.cinemacore.app.data.direct

import java.io.BufferedInputStream
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.util.Locale
import java.util.zip.GZIPInputStream
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.withContext

/**
 * One header on the wire. Values stay as bytes because the H5 web gateway
 * checks the exact byte sequence `h5sec` + `0xA0`: any text encoder would turn
 * U+00A0 into UTF-8 `C2 A0` and the gateway answers 403.
 */
class RawHeader(val name: String, val value: ByteArray) {
    companion object {
        fun text(name: String, value: String): RawHeader =
            RawHeader(name, value.toByteArray(Charsets.UTF_8))
    }
}

/** The status, headers, and body of one raw HTTP/1.1 GET. */
class RawHttpResponse(
    val status: Int,
    private val headers: Map<String, List<String>>,
    val body: ByteArray,
) {
    fun header(name: String): String? = headers[name.lowercase(Locale.ROOT)]?.lastOrNull()
}

class RawHttpException(message: String, cause: Throwable? = null) : Exception(message, cause)

/**
 * Minimal HTTP/1.1 GET client that writes header values byte-for-byte.
 *
 * The H5 play/detail calls need a raw `0xA0` trailing byte in `x-fetc-url`,
 * which OkHttp cannot emit: it trims U+00A0 from header values and encodes
 * everything else as UTF-8. This client only has to fetch small JSON bodies,
 * so it deliberately supports the narrow subset those calls use: GET, TLS with
 * hostname verification + SNI, Content-Length/chunked/close-delimited bodies,
 * gzip, and redirects.
 */
class RawHttpClient(
    private val connectTimeoutMillis: Int = 12_000,
    private val readTimeoutMillis: Int = 12_000,
    private val maxResponseBytes: Int = 8 shl 20,
) {
    suspend fun get(url: String, headers: List<RawHeader>): RawHttpResponse =
        withContext(Dispatchers.IO) {
            execute(url, headers, redirects = 3, job = coroutineContext[Job])
        }

    private fun execute(
        url: String,
        headers: List<RawHeader>,
        redirects: Int,
        job: Job?,
    ): RawHttpResponse {
        val uri = try {
            URI(url)
        } catch (error: Exception) {
            throw RawHttpException("Invalid URL", error)
        }
        val scheme = uri.scheme?.lowercase(Locale.ROOT)
            ?: throw RawHttpException("URL has no scheme")
        if (scheme != "http" && scheme != "https") {
            throw RawHttpException("Unsupported scheme: $scheme")
        }
        val host = uri.host ?: throw RawHttpException("URL has no host")
        val defaultPort = if (scheme == "https") 443 else 80
        val port = if (uri.port > 0) uri.port else defaultPort
        val target = buildString {
            append(uri.rawPath?.takeIf { it.isNotEmpty() } ?: "/")
            uri.rawQuery?.let { append('?').append(it) }
        }
        val requestHead = buildRequestHead(host, port, defaultPort, target, headers)
        val response = send(scheme, host, port, requestHead, job)
        if (redirects > 0 && response.status in REDIRECT_STATUSES) {
            val location = response.header("location")
            if (!location.isNullOrBlank()) {
                val next = uri.resolve(location).toString()
                return execute(
                    next,
                    headers.filterNot {
                        it.name.equals("Host", ignoreCase = true) ||
                            it.name.equals("Referer", ignoreCase = true)
                    },
                    redirects - 1,
                    job,
                )
            }
        }
        return response
    }

    private fun buildRequestHead(
        host: String,
        port: Int,
        defaultPort: Int,
        target: String,
        headers: List<RawHeader>,
    ): ByteArray {
        val hostHeader = if (port == defaultPort) host else "$host:$port"
        val out = ByteArrayOutputStream()
        fun writeAscii(text: String) {
            out.write(text.toByteArray(Charsets.US_ASCII))
        }
        writeAscii("GET $target HTTP/1.1\r\n")
        writeAscii("Host: $hostHeader\r\n")
        for (header in headers) {
            writeAscii("${header.name}: ")
            out.write(header.value)
            writeAscii("\r\n")
        }
        writeAscii("\r\n")
        return out.toByteArray()
    }

    private fun send(
        scheme: String,
        host: String,
        port: Int,
        requestHead: ByteArray,
        job: Job?,
    ): RawHttpResponse {
        val socket = Socket()
        val cancelHandle = job?.invokeOnCompletion { cause ->
            if (cause != null) runCatching { socket.close() }
        }
        try {
            socket.connect(InetSocketAddress(host, port), connectTimeoutMillis)
            socket.soTimeout = readTimeoutMillis
            val wire: Socket = if (scheme == "https") {
                val ssl = (SSLSocketFactory.getDefault() as SSLSocketFactory)
                    .createSocket(socket, host, port, true) as SSLSocket
                val params = ssl.sslParameters
                params.endpointIdentificationAlgorithm = "HTTPS"
                if (!isIpLiteral(host)) {
                    runCatching { params.serverNames = listOf(SNIHostName(host)) }
                }
                ssl.sslParameters = params
                ssl.startHandshake()
                ssl
            } else {
                socket
            }
            val out = wire.getOutputStream()
            out.write(requestHead)
            out.flush()
            val input = BufferedInputStream(wire.getInputStream())
            return readResponse(input)
        } catch (error: RawHttpException) {
            throw error
        } catch (error: Exception) {
            throw RawHttpException(error.message ?: "HTTP transport failed", error)
        } finally {
            cancelHandle?.dispose()
            runCatching { socket.close() }
        }
    }

    private fun readResponse(input: BufferedInputStream): RawHttpResponse {
        var head = readHead(input)
        while (head.status in 100..199) {
            head = readHead(input)
        }
        val headers = head.headers
        val transferEncoding = headers["transfer-encoding"]?.lastOrNull()?.lowercase(Locale.ROOT).orEmpty()
        val body = when {
            transferEncoding.contains("chunked") -> readChunked(input)
            headers["content-length"] != null -> {
                val length = headers["content-length"]!!.lastOrNull()?.trim()?.toLongOrNull()
                    ?: throw RawHttpException("Invalid Content-Length")
                if (length < 0 || length > maxResponseBytes) {
                    throw RawHttpException("Response body too large: $length")
                }
                readExact(input, length.toInt())
            }
            else -> readUntilEof(input)
        }
        val encoding = headers["content-encoding"]?.lastOrNull()?.lowercase(Locale.ROOT).orEmpty()
        val decoded = if (encoding.contains("gzip")) gunzip(body) else body
        return RawHttpResponse(head.status, headers, decoded)
    }

    private data class Head(
        val status: Int,
        val headers: Map<String, List<String>>,
    )

    private fun readHead(input: InputStream): Head {
        val statusLine = readLine(input, 8192)
            ?: throw RawHttpException("Connection closed before response")
        val parts = statusLine.split(' ', limit = 3)
        val status = parts.getOrNull(1)?.toIntOrNull()
            ?: throw RawHttpException("Malformed status line")
        val headers = LinkedHashMap<String, MutableList<String>>()
        var headerBytes = 0
        while (true) {
            val line = readLine(input, 65536)
                ?: throw RawHttpException("Connection closed inside response headers")
            if (line.isEmpty()) break
            headerBytes += line.length + 2
            if (headerBytes > 256 * 1024) {
                throw RawHttpException("Response headers too large")
            }
            val colon = line.indexOf(':')
            if (colon <= 0) continue
            val name = line.substring(0, colon).trim().lowercase(Locale.ROOT)
            val value = line.substring(colon + 1).trim()
            headers.getOrPut(name) { mutableListOf() }.add(value)
        }
        return Head(status, headers)
    }

    private fun readLine(input: InputStream, limit: Int): String? {
        val out = StringBuilder()
        var sawAny = false
        while (true) {
            val byte = try {
                input.read()
            } catch (error: Exception) {
                throw RawHttpException(error.message ?: "Read failed", error)
            }
            if (byte == -1) {
                return if (sawAny) out.toString() else null
            }
            sawAny = true
            if (byte == '\n'.code) {
                if (out.isNotEmpty() && out[out.length - 1] == '\r') {
                    out.setLength(out.length - 1)
                }
                return out.toString()
            }
            if (out.length >= limit) throw RawHttpException("Response line too long")
            out.append((byte and 0xFF).toChar())
        }
    }

    private fun readExact(input: InputStream, length: Int): ByteArray {
        val bytes = ByteArray(length)
        var offset = 0
        while (offset < length) {
            val read = input.read(bytes, offset, length - offset)
            if (read == -1) throw RawHttpException("Response body ended early")
            offset += read
        }
        return bytes
    }

    private fun readUntilEof(input: InputStream): ByteArray {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        while (true) {
            val read = input.read(buffer)
            if (read == -1) break
            if (out.size() + read > maxResponseBytes) throw RawHttpException("Response body too large")
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }

    private fun readChunked(input: InputStream): ByteArray {
        val out = ByteArrayOutputStream()
        while (true) {
            val sizeLine = readLine(input, 8192)
                ?: throw RawHttpException("Chunked body ended early")
            val sizeText = sizeLine.substringBefore(';').trim()
            val size = sizeText.toIntOrNull(16)
                ?: throw RawHttpException("Invalid chunk size")
            if (size == 0) {
                while (true) {
                    val trailer = readLine(input, 8192) ?: break
                    if (trailer.isEmpty()) break
                }
                break
            }
            if (size < 0 || out.size() + size > maxResponseBytes) {
                throw RawHttpException("Response body too large")
            }
            out.write(readExact(input, size))
            val terminator = readLine(input, 8192)
                ?: throw RawHttpException("Chunked body ended early")
            if (terminator.isNotEmpty()) throw RawHttpException("Malformed chunk terminator")
        }
        return out.toByteArray()
    }

    private fun gunzip(body: ByteArray): ByteArray = try {
        GZIPInputStream(ByteArrayInputStream(body)).use { stream ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (true) {
                val read = stream.read(buffer)
                if (read == -1) break
                if (out.size() + read > maxResponseBytes) throw RawHttpException("Response body too large")
                out.write(buffer, 0, read)
            }
            out.toByteArray()
        }
    } catch (error: Exception) {
        throw RawHttpException("Invalid gzip response", error)
    }

    private fun isIpLiteral(host: String): Boolean =
        host.contains(':') || host.all { it.isDigit() || it == '.' }

    private companion object {
        val REDIRECT_STATUSES = setOf(301, 302, 303, 307, 308)
    }
}
