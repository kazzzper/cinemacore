package com.cinemacore.app.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ThenkiriDetectorTest {
    private val page = """
        <html><body>
          <a href="https://downloadwella.com/c1/Some.Show.S01E01.720p.mkv.html?token=abc#top">1</a>
          <a href="https://downloadwella.com/c2/Some.Show.S01E02.1080p.mkv.html">2</a>
          <a href="https://downloadwella.com/c2/Some.Show.S01E02.1080p.mkv.html">duplicate</a>
          <a href="https://downloadwella.com/other/page">not a gate</a>
          <a href="https://example.com/c1/file.html">other host</a>
        </body></html>
    """.trimIndent()

    @Test
    fun gateLinksKeepOnlyDownloadWellaPages() {
        val links = ThenkiriDetector.gateLinks(page)
        assertEquals(
            listOf(
                "https://downloadwella.com/c1/Some.Show.S01E01.720p.mkv.html",
                "https://downloadwella.com/c2/Some.Show.S01E02.1080p.mkv.html",
            ),
            links,
        )
    }

    @Test
    fun titleMatchesIgnoresReleaseNoise() {
        assertTrue(ThenkiriDetector.titleMatches("Some Show Season 1", "Some Show"))
        assertTrue(ThenkiriDetector.titleMatches("Some Show", "some show"))
        assertTrue(ThenkiriDetector.titleMatches("VisionQuest S01 (Complete)", "Vision Quest"))
        assertFalse(ThenkiriDetector.titleMatches("Other Show", "Some Show"))
    }

    @Test
    fun qualityFallsBackToSourceOrContainer() {
        assertEquals("1080p", ThenkiriDetector.qualityFor("Some.Show.S01E01.1080p.WEB-DL.mkv"))
        assertEquals("WEBRip", ThenkiriDetector.qualityFor("Movie.2026.WEBRip.mkv"))
        assertEquals("MKV", ThenkiriDetector.qualityFor("VisionQuest.S01E01.(NKIRI.COM).mkv"))
        assertEquals(null, ThenkiriDetector.qualityFor("clip"))
    }

    @Test
    fun searchQueriesStripDubTagsAndPreferYear() {
        assertTrue(ThenkiriDetector.titleMatches("VisionQuest", "VisionQuest [Hindi]"))
        assertEquals(
            listOf("VisionQuest 2026", "VisionQuest"),
            ThenkiriDetector.searchQueries("VisionQuest [Hindi]", 2026, 0, 0),
        )
        assertEquals(
            listOf("Some Show Season 2", "Some Show"),
            ThenkiriDetector.searchQueries("Some Show [English]", 0, 2, 0),
        )
    }

    @Test
    fun apostrophesPostSeasonAndWetafilesHost() {
        assertEquals(
            listOf("You Cant Leave 2026", "You Cant Leave"),
            ThenkiriDetector.searchQueries("You Can’t Leave", 2026, 0, 0),
        )
        assertTrue(
            ThenkiriDetector.titleMatches(
                "True to the Game: Quadir’s Redemption",
                "True to the Game: Quadirs Redemption",
            ),
        )
        assertEquals(2, ThenkiriDetector.postSeason("On Your Ground S02 (Episode 1 & 2 Added) | Korean Drama"))
        assertEquals(1, ThenkiriDetector.postSeason("Some Show Season 1 (2026) | Download"))
        assertEquals(
            listOf("https://wetafiles.com/code/Show.S01E01.mkv.html"),
            ThenkiriDetector.gateLinks("""<a href="https://wetafiles.com/code/Show.S01E01.mkv.html">x</a>"""),
        )
    }

    @Test
    fun splitPostTitleAndEpisodeMarker() {
        val (name, year) = ThenkiriDetector.splitPostTitle("Some Show (2026) | Download Complete")
        assertEquals("Some Show", name)
        assertEquals(2026, year)

        val (season, episode, hasEp) = ThenkiriDetector.parseEpisode("Some.Show.S01E02.1080p.mkv")
        assertEquals(1, season)
        assertEquals(2, episode)
        assertTrue(hasEp)

        val (noSeason, noEpisode, missing) = ThenkiriDetector.parseEpisode("Some.Show.1080p.mkv")
        assertEquals(0, noSeason)
        assertEquals(0, noEpisode)
        assertFalse(missing)
    }
}
