package com.cinemacore.app.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SubtitleTimingTest {
    @Test
    fun `identity leaves the document untouched`() {
        val timing = SubtitleTiming.IDENTITY
        assertEquals(12.5, timing.subtitleTime(12.5), 1e-9)
        assertEquals(0.0, timing.delay(12.5), 1e-9)
        assertTrue(timing.isIdentity)
    }

    @Test
    fun `a positive offset shows the caption later`() {
        val timing = SubtitleTiming(offset = 1.5)
        // At 10 s the player reads the cue that belongs at 8.5 s.
        assertEquals(8.5, timing.subtitleTime(10.0), 1e-9)
        assertEquals(1.5, timing.delay(10.0), 1e-9)
        assertFalse(timing.isIdentity)
    }

    @Test
    fun `a negative offset shows the caption earlier`() {
        val timing = SubtitleTiming(offset = -0.4)
        assertEquals(10.4, timing.subtitleTime(10.0), 1e-9)
        assertEquals(-0.4, timing.delay(10.0), 1e-9)
    }

    @Test
    fun `a rate above 1 slows a track that runs ahead`() {
        val timing = SubtitleTiming(rate = 1.04)
        // Ten minutes in, a track that ran 4% fast is read 23 seconds back.
        assertEquals(23.0769, timing.delay(600.0), 0.001)
    }

    @Test
    fun `a constant delay calibrates to an offset with no drift`() {
        val timing = SubtitleTiming.calibrated(
            positionA = 60.0,
            delayA = 1.2,
            positionB = 600.0,
            delayB = 1.2,
        )!!
        assertEquals(1.0, timing.rate, 1e-9)
        assertEquals(1.2, timing.offset, 1e-9)
        assertEquals(1.2, timing.delay(300.0), 1e-9)
    }

    @Test
    fun `a growing delay calibrates to a rate`() {
        // Four percent slow: 100 s adds four seconds of delay.
        val timing = SubtitleTiming.calibrated(
            positionA = 60.0,
            delayA = 0.0,
            positionB = 160.0,
            delayB = 4.0,
        )!!
        assertEquals(100.0 / 96.0, timing.rate, 1e-9)
        assertEquals(0.0, timing.delay(60.0), 1e-9)
        assertEquals(4.0, timing.delay(160.0), 1e-9)
    }

    @Test
    fun `two samples too close together do not calibrate`() {
        assertNull(
            SubtitleTiming.calibrated(
                positionA = 60.0,
                delayA = 0.0,
                positionB = 90.0,
                delayB = 1.0,
            ),
        )
    }

    @Test
    fun `contradictory samples do not calibrate`() {
        // A delay that grows faster than the clock means the samples disagree.
        assertNull(
            SubtitleTiming.calibrated(
                positionA = 0.0,
                delayA = 0.0,
                positionB = 60.0,
                delayB = 90.0,
            ),
        )
    }

    @Test
    fun `calibration is clamped`() {
        val timing = SubtitleTiming.calibrated(
            positionA = 0.0,
            delayA = 0.0,
            positionB = 60.0,
            delayB = 12.0,
        )!!
        // 60 / 48 = 1.25, clipped to the 1.10 ceiling.
        assertEquals(1.10, timing.rate, 1e-9)
    }

    @Test
    fun `storage keys separate title language and source`() {
        val a = SubtitleTiming.key("42", "English", SubtitleProvider.PROVIDER)
        val b = SubtitleTiming.key("42", "english", SubtitleProvider.PROVIDER)
        val c = SubtitleTiming.key("42", "English", SubtitleProvider.COMMUNITY)
        assertEquals(a, b)
        assertTrue(a != c)
        assertEquals("42|english|provider", a)
    }

    @Test
    fun `language matching tolerates the spellings the sources emit`() {
        assertTrue(SubtitleLanguages.matches("English", "en"))
        assertTrue(SubtitleLanguages.matches("eng", "en"))
        assertTrue(SubtitleLanguages.matches("English (US)", "en"))
        assertTrue(SubtitleLanguages.matches("German", "de"))
        assertTrue(SubtitleLanguages.matches("ger", "de"))
        assertTrue(SubtitleLanguages.matches("Hindi", "hi"))
        assertFalse(SubtitleLanguages.matches("Bengali", "en"))
        assertFalse(SubtitleLanguages.matches("English", "hi"))
    }
}
