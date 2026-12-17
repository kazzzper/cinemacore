package com.cinemacore.app.data.direct

import com.cinemacore.app.domain.FilterMatcher
import com.cinemacore.app.domain.FilterSelection
import com.cinemacore.app.domain.StremioProtocol
import com.cinemacore.app.domain.Subject
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DiscoveryExtrasTest {
    private fun sharedFixture(name: String): String {
        val candidates = listOf(
            "../../../contracts/fixtures/$name",
            "../../contracts/fixtures/$name",
            "contracts/fixtures/$name",
        )
        return candidates.map(::File).firstOrNull { it.exists() }?.readText()
            ?: error("shared fixture $name not found")
    }

    @Test
    fun discoveryFixtureDecodesSubjects() {
        val items = MovieBoxWire.searchItems(sharedFixture("discovery.json"))
        assertEquals(9, items.size)
        assertTrue(items[0].id.isNotEmpty())
        assertTrue(items[0].title.isNotEmpty())
    }

    @Test
    fun subtitleSearchFixtureDecodesCaptionHits() {
        val hits = subtitleHits(sharedFixture("subtitle-search.json"))
        assertEquals(2, hits.size)
        assertTrue(hits[0].url.endsWith(".vtt"))
        assertEquals("English", hits[0].name)
    }

    @Test
    fun liveCountryFixtureDecodesAllCountries() {
        val countries = LiveTvWire.countries(sharedFixture("tv-country-list.json"))
        assertTrue(countries.size >= 145)
        assertEquals("AF", countries.first().code)
        assertTrue(countries.first().name.isNotEmpty())
    }

    @Test
    fun liveChannelPageFixturePagesUsTenAtATime() {
        val page = LiveTvWire.channels(sharedFixture("tv-channel-list-US.json"), 1)
        assertEquals(1, page.page)
        assertEquals(10, page.items.size)
        assertTrue(page.hasMore)
        assertTrue(page.items.first().hlsUrl != null)
    }

    @Test
    fun liveGbEmptyFixtureIsDesignedEmptyRegion() {
        val page = LiveTvWire.channels(sharedFixture("tv-channel-list-GB-empty.json"), 1)
        assertTrue(page.isEmptyRegion)
        assertTrue(page.items.isEmpty())
    }

    @Test
    fun stremioManifestFixtureNormalizesUrlAndListsCatalogs() {
        val manifest = StremioProtocol.parseManifest(
            "https://v3-cinemeta.strem.io/",
            sharedFixture("stremio-manifest.json"),
        )
        assertTrue(manifest != null)
        assertEquals("org.cinemeta", manifest!!.id)
        assertEquals("https://v3-cinemeta.strem.io", manifest.baseUrl)
        assertEquals(listOf("movie:top"), manifest.catalogs.map { it.stableId })
        assertEquals("Popular Movies", manifest.catalogs.first().name)
        assertEquals(null, StremioProtocol.normalizeManifestUrl("ftp://bad"))
    }

    @Test
    fun stremioCatalogFixtureDecodesCards() {
        val metas = StremioProtocol.parseCatalog(sharedFixture("stremio-catalog.json"), "movie")
        assertEquals(1, metas.size)
        assertEquals("Inception", metas.first().name)
        assertEquals("2010", metas.first().releaseInfo)
    }

    @Test
    fun stremioStreamsFixtureDropsTorrentOnlyAndLabelsQuality() {
        val streams = StremioProtocol.parseStreams(sharedFixture("stremio-streams.json"))
        assertEquals(1, streams.size)
        assertEquals("1080P", streams.first().label)
        assertTrue(streams.first().url.endsWith(".m3u8"))
    }

    @Test
    fun filterSchemaFixtureExposesGenreAndYear() {
        val groups = filterGroups(sharedFixture("filter-items.json"), 1)
        assertTrue(groups.any { it.key == "genre" && "Action" in it.values })
        assertTrue(groups.any { it.key == "year" && "2025" in it.values })
    }

    @Test
    fun browseMatcherNarrowsAndSkipsUnmappedValues() {
        val subject = Subject(id = "1", title = "Alpha", year = 2025, genres = listOf("Action"))
        assertTrue(FilterMatcher.matches(subject, FilterSelection(genre = "action")))
        assertTrue(FilterMatcher.matches(subject, FilterSelection(year = "2025")))
        assertTrue(FilterMatcher.matches(subject, FilterSelection(year = "2020s")))
        assertFalse(FilterMatcher.matches(subject, FilterSelection(genre = "NotAGenre")))
        assertFalse(FilterMatcher.matches(subject, FilterSelection(year = "1999")))
    }
}
