package com.cinemacore.app.ui.live

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import com.cinemacore.app.R
import com.cinemacore.app.domain.LiveChannel
import com.cinemacore.app.domain.LiveCountry
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.SectionTitle
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * T-070 Live TV add-on browser.
 *
 * The tab is only mounted while the local flag is on, and this screen also
 * guards every fetch, so flag-off makes zero requests. Channel entries already
 * carry their streams, so a tap plays the first HLS URL with no extra call and
 * no MovieBox headers.
 */
@Composable
fun LiveTvScreen(
    app: CinemacoreViewModel,
    onPlay: (PlaybackRequest) -> Unit,
    modifier: Modifier = Modifier,
) {
    if (!app.settings.liveTvEnabled) {
        // Flag off: no tab and no request from this screen.
        return
    }
    val scope = rememberCoroutineScope()
    var countries by remember(app.repositoryGeneration) { mutableStateOf<List<LiveCountry>>(emptyList()) }
    var loadingCountries by remember(app.repositoryGeneration) { mutableStateOf(true) }
    var countriesFailed by remember(app.repositoryGeneration) { mutableStateOf(false) }
    var selected by remember(app.repositoryGeneration) { mutableStateOf<LiveCountry?>(null) }
    var channels by remember(app.repositoryGeneration) { mutableStateOf<List<LiveChannel>>(emptyList()) }
    var page by remember(app.repositoryGeneration) { mutableIntStateOf(1) }
    var hasMore by remember(app.repositoryGeneration) { mutableStateOf(false) }
    var loadingChannels by remember(app.repositoryGeneration) { mutableStateOf(false) }
    var channelsLoaded by remember(app.repositoryGeneration) { mutableStateOf(false) }
    var channelsFailed by remember(app.repositoryGeneration) { mutableStateOf(false) }

    suspend fun loadChannels(country: LiveCountry, nextPage: Int, append: Boolean) {
        loadingChannels = true
        channelsFailed = false
        try {
            val result = app.repository.liveChannels(country.code, nextPage)
            channels = if (append) channels + result.items else result.items
            page = result.page.coerceAtLeast(nextPage)
            hasMore = result.hasMore
            channelsLoaded = true
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            channelsFailed = true
        } finally {
            loadingChannels = false
        }
    }

    LaunchedEffect(app.repositoryGeneration) {
        loadingCountries = true
        countriesFailed = false
        try {
            countries = app.repository.liveCountries()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            countriesFailed = true
        } finally {
            loadingCountries = false
        }
    }

    Column(modifier = modifier.fillMaxSize()) {
        if (selected == null) {
            SectionTitle(
                text = stringResource(R.string.nav_live),
                modifier = Modifier.padding(
                    horizontal = CinemaSpacing.screenHorizontal,
                    vertical = CinemaSpacing.x4,
                ),
            )
            when {
                loadingCountries -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }

                countriesFailed -> Column(
                    modifier = Modifier.padding(CinemaSpacing.screenHorizontal),
                    verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                ) {
                    Text(
                        text = "Live TV could not be reached.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = CinemaColors.TextSecondary,
                    )
                    TextButton(onClick = {
                        scope.launch {
                            loadingCountries = true
                            countriesFailed = false
                            countries = runCatching { app.repository.liveCountries() }
                                .onFailure { countriesFailed = true }
                                .getOrDefault(emptyList())
                            loadingCountries = false
                        }
                    }) { Text("Try again") }
                }

                countries.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(
                        text = "Live TV is not available right now.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = CinemaColors.TextSecondary,
                    )
                }

                else -> LazyColumn(
                    contentPadding = PaddingValues(
                        start = CinemaSpacing.screenHorizontal,
                        end = CinemaSpacing.screenHorizontal,
                        bottom = CinemaSpacing.x8,
                    ),
                    verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x1),
                ) {
                    items(countries, key = { it.code }) { country ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    selected = country
                                    channels = emptyList()
                                    channelsLoaded = false
                                    page = 1
                                    hasMore = false
                                    scope.launch { loadChannels(country, 1, append = false) }
                                }
                                .padding(vertical = CinemaSpacing.x3),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                        ) {
                            country.flag?.takeIf { it.isNotBlank() }?.let {
                                Text(it, style = MaterialTheme.typography.titleMedium)
                            }
                            Text(
                                text = "${country.name} · ${country.code}",
                                style = MaterialTheme.typography.bodyMedium,
                                color = CinemaColors.TextPrimary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }
        } else {
            val country = selected!!
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = CinemaSpacing.x2, vertical = CinemaSpacing.x1),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = { selected = null }) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = stringResource(R.string.action_back),
                        tint = CinemaColors.TextPrimary,
                    )
                }
                Text(
                    text = "${country.name} · ${country.code}",
                    style = MaterialTheme.typography.titleLarge,
                    color = CinemaColors.TextPrimary,
                )
            }
            when {
                loadingChannels && channels.isEmpty() -> Box(
                    Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center,
                ) { CircularProgressIndicator() }

                channelsFailed && channels.isEmpty() -> Column(
                    modifier = Modifier.padding(CinemaSpacing.screenHorizontal),
                ) {
                    Text(
                        text = "Channels could not be loaded.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = CinemaColors.TextSecondary,
                    )
                    TextButton(onClick = { scope.launch { loadChannels(country, 1, append = false) } }) {
                        Text("Try again")
                    }
                }

                // GB-style empty answer is a designed state, not an error or toast.
                channelsLoaded && channels.isEmpty() && !hasMore -> Box(
                    Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "Not available in this region",
                        style = MaterialTheme.typography.bodyMedium,
                        color = CinemaColors.TextSecondary,
                    )
                }

                else -> {
                    val listState = androidx.compose.foundation.lazy.rememberLazyListState()
                    val shouldLoadMore = androidx.compose.runtime.remember {
                        androidx.compose.runtime.derivedStateOf {
                            val info = listState.layoutInfo
                            val lastVisible = info.visibleItemsInfo.lastOrNull()?.index ?: 0
                            info.totalItemsCount > 0 && lastVisible >= info.totalItemsCount - 3
                        }
                    }
                    LaunchedEffect(shouldLoadMore.value, hasMore, loadingChannels, channels.size) {
                        if (shouldLoadMore.value && hasMore && !loadingChannels) {
                            loadChannels(country, page + 1, append = true)
                        }
                    }
                    LazyColumn(
                        state = listState,
                        contentPadding = PaddingValues(
                            start = CinemaSpacing.screenHorizontal,
                            end = CinemaSpacing.screenHorizontal,
                            top = CinemaSpacing.x2,
                            bottom = CinemaSpacing.x8,
                        ),
                        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x1),
                    ) {
                        items(channels, key = { it.id }) { channel ->
                            val url = channel.hlsUrl
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable(enabled = url != null) {
                                        if (url != null) {
                                            onPlay(
                                                PlaybackRequest(
                                                    subjectId = "live:${channel.id}",
                                                    title = channel.title,
                                                    poster = channel.logo,
                                                    directUrl = url,
                                                ),
                                            )
                                        }
                                    }
                                    .padding(vertical = CinemaSpacing.x3),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = channel.title,
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = CinemaColors.TextPrimary,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                        if (hasMore && loadingChannels) {
                            item(key = "loading-more") {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(vertical = CinemaSpacing.x3),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    CircularProgressIndicator(modifier = Modifier.size(24.dp))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
