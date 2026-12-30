package com.cinemacore.app.data

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ResourceGateTest {
    private fun vectors(): File {
        var dir: File? = File("").absoluteFile
        repeat(10) {
            val candidate = File(dir, "contracts/resource-gate-vectors.json")
            if (candidate.isFile) return candidate
            dir = dir?.parentFile
        }
        error("contracts/resource-gate-vectors.json not found")
    }

    @Test
    fun `shared vectors match the Kotlin gate parser`() {
        val root = Json.parseToJsonElement(vectors().readText()).jsonObject
        val html = root.getValue("gate_html").jsonPrimitive.content
        val fields = ResourceGateResolver.parseGateForm(html)
        assertTrue(fields != null)
        val expected = root.getValue("gate_fields").jsonObject
        expected.forEach { (key, value) ->
            assertEquals("field $key", value.jsonPrimitive.content, fields?.get(key))
        }
        val directHtml = root.getValue("direct_html").jsonPrimitive.content
        assertEquals(
            root.getValue("direct_url").jsonPrimitive.content,
            ResourceGateResolver.parseDirectLink(directHtml),
        )
        assertEquals(
            root.getValue("gate_size").jsonPrimitive.content,
            ResourceGateResolver.parseSizeLabel(html),
        )
        assertEquals(
            root.getValue("gate_bytes").jsonPrimitive.content.toLong(),
            ResourceGateResolver.parseFileSize(html),
        )
        assertEquals(
            root.getValue("gate_size").jsonPrimitive.content,
            ResourceGateResolver.parseSizeText(html),
        )
    }

    @Test
    fun `exact bytes are formatted when the gate has no size label`() {
        val page = """<a href="https://cdn.downloadwella.com/d/x/file.mkv">x</a> - 125850401 [/URL]"""
        assertEquals("120.0 MB", ResourceGateResolver.parseSizeText(page))
        assertNull(ResourceGateResolver.parseSizeText("<html>no size</html>"))
    }

    @Test
    fun `human size is a fallback when the exact byte count is absent`() {
        val page = """<span class="statd">size</span><span>1.5 GB</span>"""
        assertEquals("1.5 GB", ResourceGateResolver.parseSizeLabel(page))
        assertEquals((1.5 * 1024 * 1024 * 1024).toLong(), ResourceGateResolver.parseFileSize(page))
        assertEquals(0L, ResourceGateResolver.parseFileSize("<html>no size</html>"))
    }

    @Test
    fun `wetafiles direct links with a port are accepted`() {
        assertEquals(
            "https://nkweta1.wetafiles.com:443/d/token/file.mkv",
            ResourceGateResolver.parseDirectLink(
                """<a href="https://nkweta1.wetafiles.com:443/d/token/file.mkv">dl</a>""",
            ),
        )
    }

    @Test
    fun `missing form and foreign hosts are rejected`() {
        assertNull(ResourceGateResolver.parseGateForm("<html><body>no form</body></html>"))
        assertNull(
            ResourceGateResolver.parseDirectLink(
                """<a href="https://downloadwella.com/other/page.html">x</a>""",
            ),
        )
    }
}
