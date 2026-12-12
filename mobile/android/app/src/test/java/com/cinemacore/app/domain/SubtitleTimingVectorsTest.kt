package com.cinemacore.app.domain

import java.io.File
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Pins the timing arithmetic to `contracts/subtitle-timing-vectors.json`, the
 * fixture the iOS suite reads too.
 *
 * The two players apply the correction with the same formula but in different
 * languages; a shared fixture is what stops one of them drifting a frame.
 */
class SubtitleTimingVectorsTest {
    @Serializable
    private data class Mapping(
        val name: String,
        val position: Double,
        val offset: Double,
        val rate: Double,
        val subtitleTime: Double,
        val delay: Double,
    )

    @Serializable
    private data class Calibration(
        val name: String,
        val positionA: Double,
        val delayA: Double,
        val positionB: Double,
        val delayB: Double,
        val offset: Double? = null,
        val rate: Double? = null,
    )

    @Serializable
    private data class Vectors(
        val mappings: List<Mapping>,
        val calibrations: List<Calibration>,
    )

    @Test
    fun `every mapping vector is reproduced`() {
        for (vector in load().mappings) {
            val timing = SubtitleTiming(offset = vector.offset, rate = vector.rate)
            assertEquals(
                "${vector.name}: subtitle time",
                vector.subtitleTime,
                timing.subtitleTime(vector.position),
                1e-6,
            )
            assertEquals(
                "${vector.name}: delay",
                vector.delay,
                timing.delay(vector.position),
                1e-6,
            )
        }
    }

    @Test
    fun `every calibration vector is reproduced`() {
        for (vector in load().calibrations) {
            val timing = SubtitleTiming.calibrated(
                positionA = vector.positionA,
                delayA = vector.delayA,
                positionB = vector.positionB,
                delayB = vector.delayB,
            )
            val offset = vector.offset
            val rate = vector.rate
            if (offset == null || rate == null) {
                assertNull("${vector.name}: expected no calibration", timing)
                continue
            }
            assertTrue("${vector.name}: expected a calibration", timing != null)
            assertEquals("${vector.name}: offset", offset, timing!!.offset, 1e-6)
            assertEquals("${vector.name}: rate", rate, timing.rate, 1e-6)
        }
    }

    private fun load(): Vectors {
        val json = Json { ignoreUnknownKeys = true }
        return json.decodeFromString(
            Vectors.serializer(),
            locate().readText(),
        )
    }

    /** Walks up from the test working directory, so a moved module still finds the fixture. */
    private fun locate(): File {
        val start = File(System.getProperty("user.dir") ?: ".").absoluteFile
        var directory: File? = start
        while (directory != null) {
            val candidate = File(directory, "contracts/subtitle-timing-vectors.json")
            if (candidate.exists()) return candidate
            directory = directory.parentFile
        }
        error("contracts/subtitle-timing-vectors.json not found above $start")
    }
}
