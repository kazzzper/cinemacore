package com.cinemacore.app.ui.home

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.IconButton
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.launch
import com.cinemacore.app.R
import com.cinemacore.app.domain.ContinueWatching
import com.cinemacore.app.domain.FilterGroup
import com.cinemacore.app.domain.FilterSelection
import com.cinemacore.app.domain.LoadState
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.domain.ResumePoint
import com.cinemacore.app.domain.Section
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.Chip
import com.cinemacore.app.ui.components.ContinueWatchingCard
import com.cinemacore.app.ui.components.EditorialSpotlightCard
import com.cinemacore.app.ui.components.HomeSkeleton
import com.cinemacore.app.ui.components.HeroScrim
import com.cinemacore.app.ui.components.Top10PosterCard
import com.cinemacore.app.ui.components.NoticeBanner
import com.cinemacore.app.ui.components.Rail
import com.cinemacore.app.ui.components.RemoteImage
import com.cinemacore.app.ui.components.SectionTitle
import com.cinemacore.app.ui.components.StateView
import com.cinemacore.app.ui.components.Wordmark
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaShape
import com.cinemacore.app.ui.theme.CinemaSpacing

/** Compact hero art: a small screen still shows the first rail below it. */
private val HeroArtHeight = 300.dp

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    app: CinemacoreViewModel,
    onOpenDetail: (Subject) -> Unit,
    onPlay: (PlaybackRequest) -> Unit,
    onOpenLiveTv: () -> Unit = {},
    onOpenOttHub: () -> Unit = {},
    onOpenRankings: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    // A source change produces a different catalogue; a new key gives the
    // screen a fresh state instead of showing the previous source's page.
    val viewModel: HomeViewModel = viewModel(
        key = "home-${app.repositoryGeneration}",
        factory = HomeViewModel.factory(app.repository),
    )
    LaunchedEffect(viewModel) { viewModel.loadIfNeeded() }

    val scope = rememberCoroutineScope()
    var filterGroups by remember(app.repositoryGeneration) { mutableStateOf(emptyList<FilterGroup>()) }
    var filterSelection by remember(app.repositoryGeneration) { mutableStateOf(FilterSelection()) }
    var filteredTitles by remember(app.repositoryGeneration) { mutableStateOf<List<Subject>?>(null) }
    LaunchedEffect(app.repositoryGeneration) {
        filterGroups = runCatching { app.repository.filters(1) }.getOrDefault(emptyList())
    }
    val toggleFilter: (FilterGroup, String) -> Unit = { group, value ->
        val next = when (group.key) {
            "clear" -> FilterSelection()
            "genre" -> filterSelection.copy(genre = if (filterSelection.genre == value) "" else value)
            else -> filterSelection.copy(year = if (filterSelection.year == value) "" else value)
        }
        filterSelection = next
        scope.launch {
            filteredTitles = if (next.genre.isBlank() && next.year.isBlank()) {
                null
            } else {
                runCatching { app.repository.browse(next) }.getOrDefault(emptyList())
            }
        }
    }

    val hidden = app.settings.hiddenRails
    val loadedState = viewModel.state
    val visibleSections = remember(loadedState, hidden, app.settings.railOrder) {
        viewModel
            .visibleSections(hidden, app.settings.railOrder)
            .filter { it.items.isNotEmpty() }
    }
    val discoveryRail = remember(viewModel.discovery, hidden) {
        if (viewModel.discovery.isNotEmpty() && "Discovery" !in hidden) {
            listOf(Section("Discovery", viewModel.discovery))
        } else {
            emptyList()
        }
    }
    // The app owns this rail: resume points live on the device, so a provider
    // session that stops returning a continue row cannot take it away.
    val resume = remember(hidden, app.history) {
        if (ContinueWatching.TITLE in hidden) {
            emptyList()
        } else {
            ContinueWatching.points(app.history)
        }
    }
    val hasContent = discoveryRail.isNotEmpty() || visibleSections.isNotEmpty() || resume.isNotEmpty()
    val displayState: LoadState<List<Section>> = when (loadedState) {
        LoadState.Idle -> LoadState.Idle
        LoadState.Loading -> LoadState.Loading
        LoadState.Empty -> LoadState.Empty
        is LoadState.Failed -> loadedState
        is LoadState.Locked -> loadedState
        is LoadState.Loaded ->
            if (!hasContent) LoadState.Empty else LoadState.Loaded(discoveryRail + visibleSections)
    }
    val allRailsHidden = loadedState is LoadState.Loaded &&
        !hasContent &&
        hidden.isNotEmpty()
    val partial = loadedState is LoadState.Loaded &&
        hasContent &&
        hidden.isNotEmpty()
    val emptyTitle = stringResource(
        if (allRailsHidden) R.string.home_all_hidden_title else R.string.home_empty_title,
    )
    val emptyMessage = stringResource(
        if (allRailsHidden) R.string.home_all_hidden_message else R.string.home_empty_message,
    )

    Column(
        modifier = modifier
            .fillMaxSize()
    ) {
        HomeHeader(
            liveTvEnabled = app.settings.liveTvEnabled,
            ottHubEnabled = app.settings.ottHubEnabled,
            onOpenLiveTv = onOpenLiveTv,
            onOpenOttHub = onOpenOttHub,
        )
        HomeTopNavPills(
            filterGroups = filterGroups.filter { it.key == "genre" || it.key == "year" },
            filterSelection = filterSelection,
            onOpenRankings = onOpenRankings,
            onToggleFilter = toggleFilter,
        )
        PullToRefreshBox(
            isRefreshing = viewModel.isRefreshing,
            onRefresh = viewModel::refresh,
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
        ) {
            StateView(
                state = displayState,
                emptyTitle = emptyTitle,
                emptyMessage = emptyMessage,
                loadingMessage = stringResource(R.string.home_loading),
                loading = { HomeSkeleton() },
                onRetry = viewModel::load,
                modifier = Modifier.fillMaxSize(),
            ) { sections ->
                HomeContent(
                    sections = sections,
                    resume = resume,
                    showHiddenNotice = partial,
                    onOpenDetail = onOpenDetail,
                    onPlay = onPlay,
                    isSaved = { subject -> app.isInWatchlist(subject.id) },
                    onToggleWatchlist = { subject ->
                        scope.launch { app.toggleWatchlist(subject) }
                    },
                    filteredTitles = filteredTitles,
                )
            }
        }
    }
}

@Composable
private fun HomeHeader(
    liveTvEnabled: Boolean,
    ottHubEnabled: Boolean,
    onOpenLiveTv: () -> Unit,
    onOpenOttHub: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                start = CinemaSpacing.screenHorizontal,
                end = CinemaSpacing.x2,
                top = CinemaSpacing.x3,
                bottom = CinemaSpacing.x1,
            ),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Wordmark(Modifier.weight(1f))
        if (liveTvEnabled) {
            IconButton(onClick = onOpenLiveTv) {
                Icon(
                    imageVector = Icons.Filled.LiveTv,
                    contentDescription = "Live TV",
                    tint = CinemaColors.TextPrimary,
                )
            }
        }
        if (ottHubEnabled) {
            IconButton(onClick = onOpenOttHub) {
                Icon(
                    imageVector = Icons.Filled.GridView,
                    contentDescription = "OTT Hub",
                    tint = CinemaColors.TextPrimary,
                )
            }
        }
    }
}

@Composable
private fun HomeTopNavPills(
    filterGroups: List<FilterGroup>,
    filterSelection: FilterSelection,
    onOpenRankings: () -> Unit,
    onToggleFilter: (FilterGroup, String) -> Unit,
) {
    var showFilterSheet by remember { mutableStateOf(false) }
    val activeFilter = filterSelection.genre.isNotEmpty() || filterSelection.year.isNotEmpty()
    val filterLabel = listOf(filterSelection.genre, filterSelection.year)
        .filter { it.isNotBlank() }
        .joinToString(" · ")

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(CinemaColors.Background.copy(alpha = 0.92f)),
    ) {
        LazyRow(
            contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            item(key = "pill-top") {
                // The pill stays compact; the clickable box supplies the 48 dp
                // Android touch target around it.
                Box(
                    modifier = Modifier
                        .heightIn(min = 48.dp)
                        .clickable(onClick = onOpenRankings),
                    contentAlignment = Alignment.Center,
                ) {
                    Chip(text = "Top Today", prominent = false)
                }
            }
            if (filterGroups.isNotEmpty()) {
                item(key = "pill-categories") {
                    Box(
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .clickable { showFilterSheet = true },
                        contentAlignment = Alignment.Center,
                    ) {
                        Chip(
                            text = if (activeFilter) "$filterLabel ▾" else "Categories ▾",
                            prominent = activeFilter,
                        )
                    }
                }
                if (activeFilter) {
                    item(key = "pill-clear") {
                        Box(
                            modifier = Modifier
                                .heightIn(min = 48.dp)
                                .clickable {
                                    onToggleFilter(FilterGroup("clear", "Clear", emptyList()), "")
                                },
                            contentAlignment = Alignment.Center,
                        ) {
                            Chip(text = "Clear ✕", prominent = false)
                        }
                    }
                }
            }
        }
    }
    if (showFilterSheet) {
        NetflixCategoriesOverlay(
            filterGroups = filterGroups,
            filterSelection = filterSelection,
            onToggleFilter = onToggleFilter,
            onDismiss = { showFilterSheet = false },
        )
    }
}

@Composable
private fun NetflixCategoriesOverlay(
    filterGroups: List<FilterGroup>,
    filterSelection: FilterSelection,
    onToggleFilter: (FilterGroup, String) -> Unit,
    onDismiss: () -> Unit,
) {
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(CinemaColors.Background.copy(alpha = 0.94f)),
        ) {
            androidx.compose.foundation.lazy.LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(top = 64.dp, bottom = 120.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                item(key = "all-categories") {
                    val isAll = filterSelection.genre.isEmpty() && filterSelection.year.isEmpty()
                    Text(
                        text = "All Categories",
                        style = if (isAll) MaterialTheme.typography.headlineSmall else MaterialTheme.typography.titleLarge,
                        color = if (isAll) CinemaColors.TextPrimary else CinemaColors.TextSecondary,
                        modifier = Modifier
                            .clickable {
                                onToggleFilter(FilterGroup("clear", "Clear", emptyList()), "")
                                onDismiss()
                            }
                            .padding(horizontal = 24.dp, vertical = 6.dp),
                    )
                }
                filterGroups.forEach { group ->
                    item(key = "header-${group.key}") {
                        Text(
                            text = if (group.key == "genre") "GENRES" else "YEARS",
                            style = MaterialTheme.typography.labelSmall,
                            color = CinemaColors.Accent,
                            modifier = Modifier.padding(top = 8.dp),
                        )
                    }
                    items(group.values.take(18), key = { "${group.key}-$it" }) { value ->
                        val selected = if (group.key == "genre") {
                            filterSelection.genre == value
                        } else {
                            filterSelection.year == value
                        }
                        Text(
                            text = value,
                            style = if (selected) MaterialTheme.typography.headlineSmall else MaterialTheme.typography.titleLarge,
                            color = if (selected) CinemaColors.TextPrimary else CinemaColors.TextSecondary,
                            modifier = Modifier
                                .clickable {
                                    onToggleFilter(group, value)
                                    onDismiss()
                                }
                                .padding(horizontal = 24.dp, vertical = 6.dp),
                        )
                    }
                }
            }
            IconButton(
                onClick = onDismiss,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 32.dp)
                    .size(56.dp)
                    .clip(androidx.compose.foundation.shape.CircleShape)
                    .background(CinemaColors.TextPrimary),
            ) {
                Icon(
                    imageVector = Icons.Filled.Close,
                    contentDescription = "Close categories",
                    tint = CinemaColors.Background,
                )
            }
        }
    }
}

@Composable
private fun HomeContent(
    sections: List<Section>,
    resume: List<ResumePoint>,
    showHiddenNotice: Boolean,
    onOpenDetail: (Subject) -> Unit,
    onPlay: (PlaybackRequest) -> Unit,
    isSaved: (Subject) -> Boolean,
    onToggleWatchlist: (Subject) -> Unit,
    filteredTitles: List<Subject>?,
) {
    val featured = sections.firstOrNull { it.items.isNotEmpty() }?.items?.firstOrNull()
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(
            top = CinemaSpacing.x2,
            bottom = CinemaSpacing.x8,
        ),
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x6),
    ) {
        if (showHiddenNotice) {
            item(key = "hidden-rails-notice") {
                NoticeBanner(text = stringResource(R.string.home_hidden_rails_notice))
            }
        }
        if (filteredTitles != null) {
            if (filteredTitles.isEmpty()) {
                item(key = "filtered-empty") {
                    Text(
                        text = "No titles match. Clear a filter to see the rest of the catalogue.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = CinemaColors.TextSecondary,
                        modifier = Modifier.padding(horizontal = CinemaSpacing.screenHorizontal),
                    )
                }
            } else {
                item(key = "filtered-rail") {
                    Rail(
                        section = Section("Filtered", filteredTitles),
                        onSubjectClick = onOpenDetail,
                    )
                }
            }
            return@LazyColumn
        }
        if (featured != null) {
            item(key = "hero-${featured.id}") {
                Hero(
                    subject = featured,
                    saved = isSaved(featured),
                    onOpenDetail = onOpenDetail,
                    onPlay = onPlay,
                    onToggleWatchlist = { onToggleWatchlist(featured) },
                )
            }
        }
        if (resume.isNotEmpty()) {
            item(key = ContinueWatching.TITLE) {
                ContinueWatchingRail(points = resume, onPlay = onPlay)
            }
        }
        itemsIndexed(
            items = sections,
            key = { index, section -> "rail-$index-${section.title}" },
        ) { index, section ->
            if (section.title == "Discovery") {
                DiscoverySpotlightRail(
                    section = section,
                    onSubjectClick = onOpenDetail,
                )
            } else if (index == 0 && section.items.size >= 3) {
                Top10Rail(
                    section = section,
                    onSubjectClick = onOpenDetail,
                )
            } else {
                Rail(
                    section = section,
                    onSubjectClick = onOpenDetail,
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun HomeFilterSheet(
    filterGroups: List<FilterGroup>,
    filterSelection: FilterSelection,
    onToggleFilter: (FilterGroup, String) -> Unit,
    onDismiss: () -> Unit,
) {
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        containerColor = CinemaColors.Surface,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x4),
            verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x4),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "Categories & Filters",
                    style = MaterialTheme.typography.titleLarge,
                    color = CinemaColors.TextPrimary,
                    modifier = Modifier.weight(1f),
                )
                if (filterSelection.genre.isNotEmpty() || filterSelection.year.isNotEmpty()) {
                    TextButton(
                        onClick = { onToggleFilter(FilterGroup("clear", "Clear", emptyList()), "") },
                    ) {
                        Text("Clear")
                    }
                }
            }
            filterGroups.forEach { group ->
                Text(
                    text = if (group.key == "genre") "GENRE" else "YEAR",
                    style = MaterialTheme.typography.labelSmall,
                    color = CinemaColors.TextSecondary,
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                    verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                ) {
                    group.values.take(18).forEach { value ->
                        val selected = if (group.key == "genre") {
                            filterSelection.genre == value
                        } else {
                            filterSelection.year == value
                        }
                        Chip(
                            text = value,
                            prominent = selected,
                            modifier = Modifier.clickable { onToggleFilter(group, value) },
                        )
                    }
                }
            }
            Spacer(Modifier.height(CinemaSpacing.x4))
        }
    }
}

@Composable
private fun DiscoverySpotlightRail(
    section: Section,
    onSubjectClick: (Subject) -> Unit,
) {
    Column(Modifier.fillMaxWidth()) {
        SectionTitle(
            text = section.title,
            modifier = Modifier.padding(horizontal = CinemaSpacing.screenHorizontal),
        )
        Spacer(Modifier.height(CinemaSpacing.x3))
        LazyRow(
            contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal),
            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
        ) {
            itemsIndexed(
                items = section.items,
                key = { _, subject -> "disc-${subject.id}" },
            ) { _, subject ->
                EditorialSpotlightCard(
                    subject = subject,
                    eyebrow = (subject.kind ?: "featured").uppercase(),
                    hook = subject.year?.toString(),
                    onClick = { onSubjectClick(subject) },
                )
            }
        }
    }
}

@Composable
private fun Top10Rail(
    section: Section,
    onSubjectClick: (Subject) -> Unit,
) {
    Column(Modifier.fillMaxWidth()) {
        SectionTitle(
            text = section.title,
            modifier = Modifier.padding(horizontal = CinemaSpacing.screenHorizontal),
        )
        Spacer(Modifier.height(CinemaSpacing.x3))
        LazyRow(
            contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal),
            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
        ) {
            itemsIndexed(
                items = section.items.take(10),
                key = { _, subject -> subject.id },
            ) { idx, subject ->
                Top10PosterCard(
                    subject = subject,
                    rank = idx + 1,
                    onClick = { onSubjectClick(subject) },
                )
            }
        }
    }
}

@Composable
private fun ContinueWatchingRail(
    points: List<ResumePoint>,
    onPlay: (PlaybackRequest) -> Unit,
) {
    Column(Modifier.fillMaxWidth()) {
        SectionTitle(
            text = ContinueWatching.TITLE,
            modifier = Modifier.padding(horizontal = CinemaSpacing.screenHorizontal),
        )
        Spacer(Modifier.height(CinemaSpacing.x3))
        LazyRow(
            contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal),
            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
        ) {
            items(
                items = points,
                key = { "${it.subjectId}-${it.season}-${it.episode}" },
            ) { point ->
                val req = PlaybackRequest.fromResume(point)
                val subject = Subject(
                    id = point.subjectId,
                    title = point.title,
                    poster = point.poster,
                    kind = if (point.episode == null) "movie" else "series",
                )
                val remaining = remainingText(point)
                val label = buildList {
                    if (point.season != null && point.episode != null) {
                        add("S${point.season}E${point.episode}")
                    }
                    remaining?.let(::add)
                }.joinToString(" · ")
                ContinueWatchingCard(
                    subject = subject,
                    progress = point.progress,
                    subtitle = label.ifEmpty { null },
                    onClick = { onPlay(req) },
                )
            }
        }
    }
}

@Composable
private fun Hero(
    subject: Subject,
    saved: Boolean,
    onOpenDetail: (Subject) -> Unit,
    onPlay: (PlaybackRequest) -> Unit,
    onToggleWatchlist: () -> Unit,
) {
    Column(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = CinemaSpacing.screenHorizontal),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(HeroArtHeight)
                .clip(RoundedCornerShape(CinemaShape.large)),
        ) {
            RemoteImage(
                url = subject.poster,
                modifier = Modifier.fillMaxSize(),
                contentDescription = subject.title,
                contentScale = ContentScale.Crop,
                crossfade = true,
            )
            Box(
                Modifier
                    .fillMaxSize()
                    .background(HeroScrim),
            )
            Column(
                Modifier
                    .align(Alignment.BottomStart)
                    .padding(CinemaSpacing.x4),
            ) {
                Text(
                    text = stringResource(R.string.home_featured),
                    style = MaterialTheme.typography.labelSmall.copy(letterSpacing = 1.4.sp),
                    color = CinemaColors.Accent,
                )
                Spacer(Modifier.height(CinemaSpacing.x1))
                Text(
                    text = subject.title,
                    style = MaterialTheme.typography.headlineMedium,
                    color = CinemaColors.TextPrimary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                val metadata = metadataLine(subject)
                if (metadata.isNotEmpty()) {
                    Spacer(Modifier.height(CinemaSpacing.x1))
                    Text(
                        text = metadata,
                        style = MaterialTheme.typography.bodyMedium,
                        color = CinemaColors.TextSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        Spacer(Modifier.height(CinemaSpacing.x3))
        Row(horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3)) {
            Button(
                onClick = { onPlay(PlaybackRequest.forSubject(subject)) },
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = 48.dp),
                shape = RoundedCornerShape(CinemaShape.small),
                colors = ButtonDefaults.buttonColors(
                    containerColor = CinemaColors.Brand,
                    contentColor = CinemaColors.TextPrimary,
                ),
            ) {
                Icon(
                    imageVector = Icons.Filled.PlayArrow,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp),
                )
                Spacer(Modifier.width(CinemaSpacing.x1))
                Text(stringResource(R.string.home_action_play))
            }
            OutlinedButton(
                onClick = onToggleWatchlist,
                modifier = Modifier.size(48.dp),
                contentPadding = PaddingValues(0.dp),
                shape = RoundedCornerShape(CinemaShape.small),
                border = BorderStroke(1.dp, CinemaColors.Separator),
                colors = ButtonDefaults.outlinedButtonColors(
                    contentColor = CinemaColors.TextPrimary,
                ),
            ) {
                Icon(
                    imageVector = if (saved) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder,
                    contentDescription = stringResource(
                        if (saved) R.string.home_watchlist_remove else R.string.home_watchlist_add,
                    ),
                    modifier = Modifier.size(18.dp),
                )
            }
            OutlinedButton(
                onClick = { onOpenDetail(subject) },
                modifier = Modifier.size(48.dp),
                contentPadding = PaddingValues(0.dp),
                shape = RoundedCornerShape(CinemaShape.small),
                border = BorderStroke(1.dp, CinemaColors.Separator),
                colors = ButtonDefaults.outlinedButtonColors(
                    contentColor = CinemaColors.TextPrimary,
                ),
            ) {
                Icon(
                    imageVector = Icons.Filled.Info,
                    contentDescription = stringResource(R.string.home_action_details),
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}

@Composable
private fun remainingText(point: ResumePoint): String? {
    val remaining = point.durationMs - point.positionMs
    if (remaining < 60_000L) return null
    return stringResource(R.string.home_min_left, (remaining / 60_000L).toInt())
}

@Composable
private fun metadataLine(subject: Subject): String {
    val parts = buildList {
        subject.yearLabel?.let { add(it) }
        subject.genres.firstOrNull()?.let { add(it) }
        if (subject.isSeries) {
            subject.seasonLabel?.let { add(it) }
        } else {
            subject.runtimeLabel?.let { add(it) }
        }
    }
    return parts.joinToString(stringResource(R.string.home_metadata_separator))
}
