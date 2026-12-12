package com.cinemacore.app.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SubtitleDocumentTest {
    @Test
    fun `a bare WEBVTT header parses`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:01.000 --> 00:00:02.000
            Hello
            """.trimIndent(),
        )
        assertEquals(1, document.cueCount)
    }

    @Test
    fun `a titled header, CRLF, a BOM and a missing blank line are tolerated`() {
        val document = SubtitleDocument(
            "\uFEFFWEBVTT - Cinemacore\r\n\r\n00:00:02.500 --> 00:00:03.000\r\nLine",
        )
        assertEquals(1, document.cueCount)
        assertEquals(2.5, active(document, 2.6)?.start ?: -1.0, 1e-9)
    }

    @Test
    fun `header metadata does not become a cue`() {
        val document = SubtitleDocument(
            """
            WEBVTT
            Kind: captions
            Language: en

            00:00:01.000 --> 00:00:02.000
            Hello
            """.trimIndent(),
        )
        assertEquals(1, document.cueCount)
    }

    @Test
    fun `NOTE, STYLE and REGION blocks are skipped`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            NOTE a comment

            STYLE
            ::cue { color: yellow }

            REGION
            id:fred

            00:00:01.000 --> 00:00:02.000
            Hello
            """.trimIndent(),
        )
        assertEquals(1, document.cueCount)
    }

    @Test
    fun `a cue identifier line is ignored`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            intro
            00:00:01.000 --> 00:00:02.000
            Hello
            """.trimIndent(),
        )
        assertEquals(1, document.cueCount)
        assertEquals("Hello", active(document, 1.5)?.text)
    }

    @Test
    fun `MM_SS_mmm is accepted alongside HH_MM_SS_mmm`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            01:02.000 --> 01:03.000
            Short
            """.trimIndent(),
        )
        assertEquals(62.0, active(document, 62.5)?.start ?: -1.0, 1e-9)
    }

    @Test
    fun `trailing cue settings are ignored`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:01.000 --> 00:00:02.000 align:start position:10%
            Hello
            """.trimIndent(),
        )
        assertEquals("Hello", active(document, 1.5)?.text)
    }

    @Test
    fun `multi-line cue text is joined with newlines`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:01.000 --> 00:00:02.000
            First
            Second
            """.trimIndent(),
        )
        assertEquals("First\nSecond", active(document, 1.5)?.text)
    }

    @Test
    fun `malformed cues are dropped, not emitted`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:02.000 --> 00:00:01.000
            Backwards

            00:00:03.000 --> not a time
            Broken

            00:00:04.000 --> 00:00:05.000

            """.trimIndent(),
        )
        assertEquals(0, document.cueCount)
    }

    @Test
    fun `comma-separated timestamps are accepted`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:01,000 --> 00:00:02,000
            Hello
            """.trimIndent(),
        )
        assertEquals(1.0, active(document, 1.5)?.start ?: -1.0, 1e-9)
    }

    @Test
    fun `cues are sorted by start time`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:05.000 --> 00:00:06.000
            Later

            00:00:01.000 --> 00:00:02.000
            Earlier
            """.trimIndent(),
        )
        assertEquals("Earlier", active(document, 1.5)?.text)
        assertEquals("Later", active(document, 5.5)?.text)
    }

    @Test
    fun `activeCue includes the start and excludes the end`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:01.000 --> 00:00:02.000
            Hello
            """.trimIndent(),
        )
        assertEquals("Hello", active(document, 1.0)?.text)
        assertNull(active(document, 2.0))
    }

    @Test
    fun `activeCue is null in the gaps and outside the document`() {
        val document = SubtitleDocument(
            """
            WEBVTT

            00:00:01.000 --> 00:00:02.000
            One

            00:00:04.000 --> 00:00:05.000
            Two
            """.trimIndent(),
        )
        assertNull(active(document, 0.5))
        assertNull(active(document, 3.0))
        assertNull(active(document, 9.0))
    }

    @Test
    fun `an empty or unusable document has no cues`() {
        assertEquals(0, SubtitleDocument("").cueCount)
        assertEquals(0, SubtitleDocument("WEBVTT\n\n").cueCount)
    }

    private fun active(document: SubtitleDocument, time: Double) = document.activeCue(time)
}
