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
    fun liveTabAppearsOnlyWhenFlagOn() {
        val tabs = tabsForShell(features = emptySet(), liveTvEnabled = true)
        assertTrue(tabs.contains(AppTab.LIVE))
    }
}
