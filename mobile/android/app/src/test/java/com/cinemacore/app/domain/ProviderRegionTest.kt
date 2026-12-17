package com.cinemacore.app.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ProviderRegionTest {
    @Test
    fun `accepts ISO alpha-2 and defaults empty to IN`() {
        assertEquals("IN", ProviderRegion.resolve("")?.code)
        assertEquals("IN", ProviderRegion.resolve("  ")?.code)
        assertEquals("US", ProviderRegion.resolve("us")?.code)
        assertEquals("America/New_York", ProviderRegion.resolve("US")?.timezone)
        assertEquals("Europe/London", ProviderRegion.resolve("GB")?.timezone)
        assertEquals("UTC", ProviderRegion.resolve("ZZ")?.timezone)
        assertNull(ProviderRegion.resolve("USA"))
        assertNull(ProviderRegion.resolve("1A"))
        assertEquals(ProviderRegion.DEFAULT_CODE, ProviderRegion.code("garbage"))
    }

    @Test
    fun `settings clamp tuning and keep provider region default`() {
        val settings = AppSettings()
        assertEquals(3, settings.maxConcurrentDownloads)
        assertEquals(10, settings.connectionsPerFile)
        assertEquals("IN", settings.providerRegionCode)
        val edited = settings.copy(maxConcurrentDownloads = 99, connectionsPerFile = 0, providerRegion = "gb")
        assertEquals(10, edited.downloadTuning.maxConcurrent)
        assertEquals(1, edited.downloadTuning.connectionsPerFile)
        assertEquals("GB", edited.providerRegionCode)
    }
}
