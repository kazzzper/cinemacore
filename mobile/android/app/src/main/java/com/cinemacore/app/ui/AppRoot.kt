package com.cinemacore.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.ui.detail.DetailScreen
import com.cinemacore.app.ui.docs.DocsScreen
import com.cinemacore.app.ui.docs.LabScreen
import com.cinemacore.app.ui.downloads.DownloadShowScreen
import com.cinemacore.app.ui.downloads.DownloadsScreen
import com.cinemacore.app.ui.home.HomeScreen
import com.cinemacore.app.ui.live.LiveTvScreen
import com.cinemacore.app.ui.ott.OttHubScreen
import com.cinemacore.app.ui.library.HistoryScreen
import com.cinemacore.app.ui.library.WatchlistScreen
import com.cinemacore.app.ui.manage.ManageCategoriesScreen
import com.cinemacore.app.ui.person.PersonScreen
import com.cinemacore.app.ui.navigation.AppRoute
import com.cinemacore.app.ui.navigation.AppTab
import com.cinemacore.app.ui.navigation.tabsForShell
import com.cinemacore.app.ui.ranking.RankingScreen
import com.cinemacore.app.ui.search.SearchScreen
import com.cinemacore.app.ui.settings.FeatureTrackingScreen
import com.cinemacore.app.ui.settings.PlaybackPreferencesScreen
import com.cinemacore.app.ui.settings.ServerHubScreen
import com.cinemacore.app.ui.settings.SettingsScreen
import com.cinemacore.app.ui.stremio.StremioScreen
import com.cinemacore.app.ui.theme.CinemaBackground
import com.cinemacore.app.ui.theme.CinemaColors

@Composable
fun CinemacoreRoot(
    app: CinemacoreViewModel,
    onPlay: (PlaybackRequest) -> Unit,
    modifier: Modifier = Modifier,
) {
    var selectedTab by rememberSaveable { mutableStateOf(AppTab.HOME) }
    val stacks = remember {
        mutableStateMapOf<AppTab, SnapshotStateList<AppRoute>>().apply {
            AppTab.entries.forEach { put(it, mutableListOf<AppRoute>().toMutableStateList()) }
        }
    }
    val stack = stacks.getValue(selectedTab)
    // An empty set means the flags have not been read yet; showing everything
    // for that instant is better than flashing a shell with no Search tab.
    val visibleTabs = remember(app.enabledFeatures, app.settings.liveTvEnabled) {
        tabsForShell(app.enabledFeatures, app.settings.liveTvEnabled)
    }
    LaunchedEffect(visibleTabs) {
        if (selectedTab !in visibleTabs) selectedTab = AppTab.HOME
    }

    fun push(route: AppRoute) {
        stacks.getValue(selectedTab).add(route)
    }

    fun pop() {
        val current = stacks.getValue(selectedTab)
        if (current.isNotEmpty()) current.removeAt(current.lastIndex)
    }

    BackHandler(enabled = stack.isNotEmpty()) { pop() }

    LaunchedEffect(Unit) {
        com.cinemacore.app.ui.components.RegionSettingsRequest.events.collect {
            selectedTab = AppTab.SETTINGS
            stacks.getValue(AppTab.SETTINGS).apply {
                clear()
                add(AppRoute.PlaybackPreferences)
            }
        }
    }
    LaunchedEffect(Unit) {
        com.cinemacore.app.ui.components.DownloadsRequest.events.collect {
            if (AppTab.DOWNLOADS in visibleTabs) {
                stacks.getValue(AppTab.DOWNLOADS).clear()
                selectedTab = AppTab.DOWNLOADS
            }
        }
    }

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        // Material's compact breakpoint: phones keep the bottom bar, wider
        // windows (landscape phones, foldables, tablets) get a navigation rail.
        val wide = maxWidth >= 600.dp
        val onSelectTab: (AppTab) -> Unit = { tab ->
            if (selectedTab == tab) {
                stacks.getValue(tab).clear()
            } else {
                selectedTab = tab
            }
        }
        CinemaBackground()
        Scaffold(
        modifier = Modifier.fillMaxSize(),
        containerColor = Color.Transparent,
        bottomBar = {
            if (!wide && stack.isEmpty()) {
                AppNavigationBar(
                    tabs = visibleTabs,
                    selected = selectedTab,
                    onSelect = onSelectTab,
                    dense = maxWidth < 360.dp,
                )
            }
        },
    ) { innerPadding ->
        Row(
            Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            if (wide && stack.isEmpty()) {
                AppNavigationRail(
                    tabs = visibleTabs,
                    selected = selectedTab,
                    onSelect = onSelectTab,
                )
            }
            Box(Modifier.weight(1f).fillMaxSize()) {
            val detail = stack.lastOrNull()
            if (detail == null) {
                when (selectedTab) {
                    AppTab.HOME -> HomeScreen(
                        app = app,
                        onOpenDetail = { subject -> push(AppRoute.Detail(subject)) },
                        onPlay = onPlay,
                        onOpenLiveTv = { push(AppRoute.LiveTV) },
                        onOpenOttHub = { push(AppRoute.OttHub) },
                        onOpenRankings = { push(AppRoute.Rankings) },
                    )
                    AppTab.SEARCH -> SearchScreen(
                        app = app,
                        onOpenDetail = { subject -> push(AppRoute.Detail(subject)) },
                        onOpenRankings = { push(AppRoute.Rankings) },
                    )
                    AppTab.WATCHLIST -> WatchlistScreen(
                        app = app,
                        onOpenDetail = { subject -> push(AppRoute.Detail(subject)) },
                        onPlay = onPlay,
                    )
                    AppTab.DOWNLOADS -> DownloadsScreen(
                        app = app,
                        onOpenDetail = { subject, season ->
                            push(AppRoute.Detail(subject, season))
                        },
                        onOpenShow = { subjectId -> push(AppRoute.DownloadShow(subjectId)) },
                        onPlay = onPlay,
                    )
                    AppTab.LIVE -> LiveTvScreen(
                        app = app,
                        onPlay = onPlay,
                    )
                    AppTab.SETTINGS -> SettingsScreen(
                        app = app,
                        onOpenHistory = { push(AppRoute.History) },
                        onOpenManage = { push(AppRoute.ManageCategories) },
                        onOpenDocs = { push(AppRoute.Docs) },
                        onOpenLab = { push(AppRoute.Lab) },
                        onOpenFeatureTracking = { push(AppRoute.FeatureTracking) },
                        onOpenServerHub = { push(AppRoute.ServerHub) },
                        onOpenPlaybackPreferences = { push(AppRoute.PlaybackPreferences) },
                        onOpenStremio = { push(AppRoute.Stremio) },
                        onOpenOttHub = { push(AppRoute.OttHub) },
                    )
                }
            } else {
                val route = detail ?: return@Box
                when (route) {
                    is AppRoute.Detail -> DetailScreen(
                        app = app,
                        subject = route.subject,
                        initialSeason = route.season,
                        onBack = ::pop,
                        onPlay = onPlay,
                        onOpenRelated = { subject -> push(AppRoute.Detail(subject)) },
                        onOpenPerson = { name -> push(AppRoute.Person(name)) },
                    )
                    is AppRoute.Player -> LaunchedEffect(route.request) {
                        // PlayerActivity is the owner of playback; this route is
                        // only a safety net for a stale saved stack.
                        pop()
                        onPlay(route.request)
                    }
                    AppRoute.History -> HistoryScreen(
                        app = app,
                        onBack = ::pop,
                        onPlay = onPlay,
                    )
                    AppRoute.ManageCategories -> ManageCategoriesScreen(
                        app = app,
                        onBack = ::pop,
                    )
                    AppRoute.Rankings -> RankingScreen(
                        app = app,
                        onBack = ::pop,
                        onOpenDetail = { subject -> push(AppRoute.Detail(subject)) },
                    )
                    AppRoute.Docs -> DocsScreen(onBack = ::pop)
                    AppRoute.Lab -> LabScreen(
                        app = app,
                        onBack = ::pop,
                    )
                    AppRoute.FeatureTracking -> FeatureTrackingScreen(
                        app = app,
                        onBack = ::pop,
                    )
                    AppRoute.ServerHub -> ServerHubScreen(
                        app = app,
                        onBack = ::pop,
                    )
                    AppRoute.PlaybackPreferences -> PlaybackPreferencesScreen(
                        app = app,
                        onBack = ::pop,
                    )
                    is AppRoute.DownloadShow -> DownloadShowScreen(
                        app = app,
                        subjectId = route.subjectId,
                        onBack = ::pop,
                        onPlay = onPlay,
                    )
                    is AppRoute.OttHub -> OttHubScreen(
                        app = app,
                        onBack = ::pop,
                        onOpenDetail = { subject -> push(AppRoute.Detail(subject)) },
                    )
                    AppRoute.LiveTV -> LiveTvScreen(
                        app = app,
                        onPlay = onPlay,
                    )
                    is AppRoute.Stremio -> StremioScreen(
                        app = app,
                        onBack = ::pop,
                        onPlay = onPlay,
                    )
                    is AppRoute.Person -> PersonScreen(
                        app = app,
                        name = route.name,
                        onBack = ::pop,
                        onOpenDetail = { subject -> push(AppRoute.Detail(subject)) },
                    )
                }
            }
            }
        }
        }
    }
}

private val tabIcons = mapOf(
    AppTab.HOME to Icons.Filled.Home,
    AppTab.SEARCH to Icons.Filled.Search,
    AppTab.WATCHLIST to Icons.Filled.Bookmark,
    AppTab.DOWNLOADS to Icons.Filled.Download,
    AppTab.SETTINGS to Icons.Filled.Settings,
    AppTab.LIVE to Icons.Filled.Tv,
)

@Composable
private fun AppNavigationBar(
    tabs: List<AppTab>,
    selected: AppTab,
    onSelect: (AppTab) -> Unit,
    dense: Boolean,
) {
    NavigationBar(
        containerColor = CinemaColors.Surface,
        tonalElevation = 0.dp,
    ) {
        tabs.forEach { tab ->
            NavigationBarItem(
                selected = selected == tab,
                onClick = { onSelect(tab) },
                icon = {
                    Icon(
                        imageVector = tabIcons.getValue(tab),
                        contentDescription = stringResource(tab.labelRes),
                    )
                },
                label = {
                    Text(
                        text = stringResource(tab.labelRes),
                        style = if (dense) {
                            MaterialTheme.typography.labelMedium.copy(
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Medium,
                                letterSpacing = 0.sp,
                            )
                        } else {
                            MaterialTheme.typography.labelMedium
                        },
                        maxLines = 1,
                        softWrap = false,
                        overflow = TextOverflow.Ellipsis,
                    )
                },
            )
        }
    }
}

@Composable
private fun AppNavigationRail(
    tabs: List<AppTab>,
    selected: AppTab,
    onSelect: (AppTab) -> Unit,
) {
    // Six tabs do not fit a landscape phone; the rail scrolls instead of clipping.
    NavigationRail(
        containerColor = CinemaColors.Surface,
        modifier = Modifier
            .fillMaxHeight()
            .verticalScroll(rememberScrollState()),
    ) {
        tabs.forEach { tab ->
            NavigationRailItem(
                selected = selected == tab,
                onClick = { onSelect(tab) },
                icon = {
                    Icon(
                        imageVector = tabIcons.getValue(tab),
                        contentDescription = stringResource(tab.labelRes),
                    )
                },
                label = { Text(stringResource(tab.labelRes)) },
            )
        }
    }
}

