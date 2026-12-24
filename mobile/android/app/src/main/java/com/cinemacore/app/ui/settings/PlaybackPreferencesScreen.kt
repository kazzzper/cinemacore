package com.cinemacore.app.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cinemacore.app.domain.DownloadTuning
import com.cinemacore.app.domain.ProviderRegion
import com.cinemacore.app.domain.SubtitleLanguages
import com.cinemacore.app.domain.VideoQualityPreference
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.launch

private val SpeedOptions = listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f)

/** Dedicated management page with tactile pill pickers for quality, speed, and subtitles. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun PlaybackPreferencesScreen(
    app: CinemacoreViewModel,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val scope = rememberCoroutineScope()

    Scaffold(
        modifier = modifier.fillMaxSize(),
        containerColor = CinemaColors.Background,
        // The shell already applies the system bars inset.
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        topBar = {
            TopAppBar(
                title = { Text("Playback & Subtitles") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = CinemaColors.Background,
                    titleContentColor = CinemaColors.TextPrimary,
                    navigationIconContentColor = CinemaColors.TextPrimary,
                ),
            )
        },
    ) { innerPadding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x4),
            verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x5),
        ) {
            PrefHeader("DEFAULT VIDEO QUALITY")
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                VideoQualityPreference.entries.forEach { pref ->
                    PillOption(
                        label = pref.label,
                        selected = app.settings.videoQuality == pref,
                        onClick = { scope.launch { app.setVideoQuality(pref) } },
                    )
                }
            }

            PrefHeader("DEFAULT PLAYBACK SPEED")
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                SpeedOptions.forEach { speed ->
                    val label = if (speed == 1f) "1×" else "${speed}×"
                    PillOption(
                        label = label,
                        selected = app.settings.playbackSpeed == speed,
                        onClick = { scope.launch { app.setPlaybackSpeed(speed) } },
                    )
                }
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(CinemaColors.Surface)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "Auto-play next episode",
                    style = MaterialTheme.typography.bodyMedium,
                    color = CinemaColors.TextPrimary,
                    modifier = Modifier.weight(1f),
                )
                Switch(
                    checked = app.settings.autoPlayNext,
                    onCheckedChange = { scope.launch { app.setAutoPlayNext(it) } },
                )
            }

            PrefHeader("PREFERRED SUBTITLE LANGUAGE")
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                PillOption(
                    label = "Any",
                    selected = app.settings.preferredLanguage.isBlank(),
                    onClick = { scope.launch { app.setPreferredLanguage("") } },
                )
                SubtitleLanguages.all.forEach { lang ->
                    PillOption(
                        label = lang.name,
                        selected = app.settings.preferredLanguage == lang.code,
                        onClick = { scope.launch { app.setPreferredLanguage(lang.code) } },
                    )
                }
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(CinemaColors.Surface)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "Always start on this language",
                    style = MaterialTheme.typography.bodyMedium,
                    color = CinemaColors.TextPrimary,
                    modifier = Modifier.weight(1f),
                )
                Switch(
                    checked = app.settings.lockSubtitleLanguage,
                    enabled = app.settings.preferredLanguage.isNotBlank(),
                    onCheckedChange = { scope.launch { app.setLockSubtitleLanguage(it) } },
                )
            }
            Spacer(Modifier.height(12.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(CinemaColors.Surface)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "Live TV (add-on)",
                    style = MaterialTheme.typography.bodyMedium,
                    color = CinemaColors.TextPrimary,
                    modifier = Modifier.weight(1f),
                )
                Switch(
                    checked = app.settings.liveTvEnabled,
                    onCheckedChange = { enabled -> scope.launch { app.setLiveTvEnabled(enabled) } },
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(CinemaColors.Surface)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "OTT Hub",
                    style = MaterialTheme.typography.bodyMedium,
                    color = CinemaColors.TextPrimary,
                    modifier = Modifier.weight(1f),
                )
                Switch(
                    checked = app.settings.ottHubEnabled,
                    onCheckedChange = { enabled -> scope.launch { app.setOttHubEnabled(enabled) } },
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(CinemaColors.Surface)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "Find downloads (resource detectors)",
                        style = MaterialTheme.typography.bodyMedium,
                        color = CinemaColors.TextPrimary,
                    )
                    Text(
                        text = "Finds download files from third-party sites. Off by default.",
                        style = MaterialTheme.typography.labelSmall,
                        color = CinemaColors.TextSecondary,
                    )
                }
                Switch(
                    checked = app.settings.resourceDetectorsEnabled,
                    onCheckedChange = { enabled ->
                        scope.launch { app.setResourceDetectorsEnabled(enabled) }
                    },
                )
            }
            RegionSection(app)
            DownloadLimitsSection(app)
            Spacer(Modifier.height(12.dp))
        }
    }
}

@Composable
private fun RegionSection(app: CinemacoreViewModel) {
    val scope = rememberCoroutineScope()
    Column(verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x3)) {
        PrefHeader("PROVIDER REGION")
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            ProviderRegion.all.forEach { region ->
                val selected = app.settings.providerRegionCode == region.code
                PillOption(
                    label = "${region.code} · ${region.name}",
                    selected = selected,
                    onClick = { app.setProviderRegion(region.code) },
                )
            }
        }
        Text(
            text = "Used for the region header, client info and timezone. Changing it starts a fresh provider session.",
            style = MaterialTheme.typography.bodySmall,
            color = CinemaColors.TextSecondary,
        )
    }
}

@Composable
private fun DownloadLimitsSection(app: CinemacoreViewModel) {
    val scope = rememberCoroutineScope()
    var concurrent by remember(app.settings.maxConcurrentDownloads) {
        mutableFloatStateOf(app.settings.downloadTuning.maxConcurrent.toFloat())
    }
    var connections by remember(app.settings.connectionsPerFile) {
        mutableFloatStateOf(app.settings.downloadTuning.connectionsPerFile.toFloat())
    }
    Column(verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x3)) {
        PrefHeader("SIMULTANEOUS DOWNLOADS")
        Text(
            text = "${concurrent.toInt()} " + if (concurrent.toInt() == 1) "item" else "items",
            style = MaterialTheme.typography.bodyMedium,
            color = CinemaColors.TextPrimary,
        )
        Slider(
            value = concurrent,
            onValueChange = { concurrent = it },
            valueRange = DownloadTuning.MIN_CONCURRENT.toFloat()..DownloadTuning.MAX_CONCURRENT.toFloat(),
            steps = DownloadTuning.MAX_CONCURRENT - DownloadTuning.MIN_CONCURRENT - 1,
            onValueChangeFinished = {
                scope.launch { app.setMaxConcurrentDownloads(concurrent.toInt()) }
            },
        )

        PrefHeader("CONNECTIONS PER FILE")
        Text(
            text = "${connections.toInt()} " +
                if (connections.toInt() == 1) "connection" else "connections",
            style = MaterialTheme.typography.bodyMedium,
            color = CinemaColors.TextPrimary,
        )
        Slider(
            value = connections,
            onValueChange = { connections = it },
            valueRange = DownloadTuning.MIN_CONNECTIONS.toFloat()..DownloadTuning.MAX_CONNECTIONS.toFloat(),
            steps = DownloadTuning.MAX_CONNECTIONS - DownloadTuning.MIN_CONNECTIONS - 1,
            onValueChangeFinished = {
                scope.launch { app.setConnectionsPerFile(connections.toInt()) }
            },
        )
        Text(
            text = "Extra transfers stay queued until a slot is free. More connections can speed up large files on a fast link.",
            style = MaterialTheme.typography.bodySmall,
            color = CinemaColors.TextSecondary,
        )
    }
}

@Composable
private fun PillOption(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .heightIn(min = 48.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(if (selected) CinemaColors.Brand else CinemaColors.Surface)
            .border(
                width = 0.75.dp,
                color = if (selected) CinemaColors.Brand else Color.White.copy(alpha = 0.1f),
                shape = RoundedCornerShape(12.dp),
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelLarge,
            color = if (selected) Color.White else CinemaColors.TextPrimary,
        )
    }
}

@Composable
private fun PrefHeader(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.labelSmall.copy(
            fontWeight = FontWeight.Bold,
            letterSpacing = 1.1.sp,
        ),
        color = CinemaColors.TextSecondary,
    )
}
