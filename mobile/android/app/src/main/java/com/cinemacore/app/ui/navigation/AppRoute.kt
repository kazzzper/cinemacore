package com.cinemacore.app.ui.navigation

import androidx.annotation.StringRes
import com.cinemacore.app.R
import com.cinemacore.app.data.Feature
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.domain.Subject

/** Every pushed destination inside one tab's stack. */
sealed interface AppRoute {
    data class Detail(
        val subject: Subject,
        val season: Int? = null,
    ) : AppRoute

    data class Player(val request: PlaybackRequest) : AppRoute

    data object History : AppRoute

    data object ManageCategories : AppRoute

    /** The source's ranked list, with its category chips. */
    data object Rankings : AppRoute

    data object Docs : AppRoute

    data object Lab : AppRoute

    data object FeatureTracking : AppRoute

    data object ServerHub : AppRoute

    data object PlaybackPreferences : AppRoute

    /** One show's downloaded seasons and episodes, inside the Downloads tab. */
    data class DownloadShow(val subjectId: String) : AppRoute

    /** T-067: one cast member and the catalogue titles that credit them. */
    data class Person(val name: String) : AppRoute

    /** T-069 device-side Stremio addon browser. */
    data object Stremio : AppRoute

    /** T-068 one row per streaming service. */
    data object OttHub : AppRoute

    data object LiveTV : AppRoute
}

enum class AppTab(
    @param:StringRes val labelRes: Int,
    /** The local flag that offers this tab; null for the shell itself. */
    val feature: Feature?,
) {
    HOME(R.string.nav_home, null),
    SEARCH(R.string.nav_search, Feature.SEARCH),
    WATCHLIST(R.string.nav_watchlist, Feature.WATCHLIST),
    DOWNLOADS(R.string.nav_downloads, Feature.DOWNLOADS),
    SETTINGS(R.string.nav_settings, null),
    LIVE(R.string.nav_live, null),
}

/**
 * T-070: tabs the shell may show. Live TV is a default-off add-on tab, so flag
 * off removes it from the shell and no screen can issue add-on requests.
 */
fun tabsForShell(features: Set<Feature>, liveTvEnabled: Boolean): List<AppTab> =
    AppTab.entries.filter { tab ->
        if (tab == AppTab.LIVE) {
            false
        } else if (features.isEmpty()) {
            true
        } else {
            tab.feature == null || tab.feature in features
        }
    }
