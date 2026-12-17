package com.cinemacore.app.ui.navigation

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TabVisibilityTest {
    @Test
    fun liveTabIsHiddenWhenFlagOff() {
        // T-070: flag off means the Live tab is not mounted, so no request runs.
        val tabs = tabsForShell(features = emptySet(), liveTvEnabled = false)
        assertFalse(tabs.contains(AppTab.LIVE))
        assertTrue(tabs.contains(AppTab.HOME))
    }

    @Test
    fun bottomBarStaysAtFiveTabsWithoutLiveTab() {
        val tabs = tabsForShell(features = emptySet(), liveTvEnabled = true)
        assertFalse(tabs.contains(AppTab.LIVE))
        assertTrue(tabs.contains(AppTab.SETTINGS))
        assertTrue(tabs.size <= 5)
    }
}
