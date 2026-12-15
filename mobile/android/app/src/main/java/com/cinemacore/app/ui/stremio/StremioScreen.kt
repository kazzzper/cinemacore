package com.cinemacore.app.ui.stremio

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.cinemacore.app.data.StremioClient
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.domain.StremioCatalogDef
import com.cinemacore.app.domain.StremioManifest
import com.cinemacore.app.domain.StremioMeta
import com.cinemacore.app.domain.StremioProtocol
import com.cinemacore.app.domain.StremioStream
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.launch

/**
 * T-069: browse installed Stremio addons on the device.
 *
 * Each addon is fetched independently; a broken addon is skipped so the rest of
 * the list still opens. Tapping a stream hands its URL to the existing player
 * through the direct-URL path, with no gateway call and no provider headers.
 */
@Composable
fun StremioScreen(
    app: CinemacoreViewModel,
    onBack: () -> Unit,
    onPlay: (PlaybackRequest) -> Unit,
    modifier: Modifier = Modifier,
) {
    val scope = rememberCoroutineScope()
    val client = remember { StremioClient() }
    var manifests by remember { mutableStateOf<List<StremioManifest>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var skipped by remember { mutableStateOf(0) }
    var draftUrl by remember { mutableStateOf("") }
    var addError by remember { mutableStateOf(false) }
    var selectedAddon by remember { mutableStateOf<StremioManifest?>(null) }
    var selectedCatalog by remember { mutableStateOf<StremioCatalogDef?>(null) }
    var metas by remember { mutableStateOf<List<StremioMeta>>(emptyList()) }
    var selectedMeta by remember { mutableStateOf<StremioMeta?>(null) }
    var streams by remember { mutableStateOf<List<StremioStream>>(emptyList()) }
    var loadingContent by remember { mutableStateOf(false) }

    suspend fun loadAddons() {
        loading = true
        val loaded = mutableListOf<StremioManifest>()
        var failed = 0
        for (url in app.settings.stremioAddonUrls) {
            val manifest = client.fetchManifest(url)
            if (manifest != null) loaded += manifest else failed++
        }
        manifests = loaded
        skipped = failed
        loading = false
    }

    LaunchedEffect(app.settings.stremioAddonUrls) {
        loadAddons()
    }

    fun goBack(): Boolean {
        when {
            selectedMeta != null -> { selectedMeta = null; streams = emptyList(); return true }
            selectedCatalog != null -> { selectedCatalog = null; metas = emptyList(); return true }
            selectedAddon != null -> { selectedAddon = null; return true }
            else -> return false
        }
    }

    Column(modifier = modifier.fillMaxSize()) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = CinemaSpacing.x2, vertical = CinemaSpacing.x1),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = { if (!goBack()) onBack() }) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = "Back",
                    tint = CinemaColors.TextPrimary,
                )
            }
            Text(
                text = selectedMeta?.name ?: selectedCatalog?.name ?: selectedAddon?.displayName ?: "Stremio add-ons",
                style = MaterialTheme.typography.titleLarge,
                color = CinemaColors.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        when {
            loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }

            selectedMeta != null -> {
                val meta = selectedMeta!!
                val type = meta.type ?: selectedCatalog?.type ?: "movie"
                LazyColumn(
                    contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x2),
                    verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x1),
                ) {
                    if (loadingContent) {
                        item { Box(Modifier.fillMaxWidth().padding(CinemaSpacing.x4), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
                    } else if (streams.isEmpty()) {
                        item {
                            Text(
                                text = "No playable streams from this add-on.",
                                style = MaterialTheme.typography.bodyMedium,
                                color = CinemaColors.TextSecondary,
                            )
                        }
                    }
                    items(streams, key = { it.id }) { stream ->
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    onPlay(
                                        PlaybackRequest(
                                            subjectId = "stremio:${meta.id}",
                                            title = meta.name,
                                            poster = meta.poster,
                                            directUrl = stream.url,
                                        ),
                                    )
                                }
                                .padding(vertical = CinemaSpacing.x3),
                        ) {
                            Text(
                                text = stream.label,
                                style = MaterialTheme.typography.titleSmall,
                                color = CinemaColors.TextPrimary,
                            )
                            stream.title?.takeIf { it.isNotBlank() }?.let {
                                Text(
                                    text = it,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = CinemaColors.TextSecondary,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }
                }
                // Load streams for the selected title once.
                LaunchedEffect(meta.id, selectedAddon?.stableId) {
                    val addon = selectedAddon ?: return@LaunchedEffect
                    loadingContent = true
                    streams = client.streams(addon, type, meta.id).orEmpty()
                    loadingContent = false
                }
            }

            selectedCatalog != null -> {
                val catalog = selectedCatalog!!
                val addon = selectedAddon
                LazyColumn(
                    contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x2),
                    verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x1),
                ) {
                    if (loadingContent) {
                        item { Box(Modifier.fillMaxWidth().padding(CinemaSpacing.x4), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
                    } else if (metas.isEmpty()) {
                        item {
                            Text(
                                text = "This catalog has no cards.",
                                style = MaterialTheme.typography.bodyMedium,
                                color = CinemaColors.TextSecondary,
                            )
                        }
                    }
                    items(metas, key = { it.id }) { meta ->
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable(enabled = addon != null) { selectedMeta = meta }
                                .padding(vertical = CinemaSpacing.x3),
                        ) {
                            Text(
                                text = meta.name,
                                style = MaterialTheme.typography.titleSmall,
                                color = CinemaColors.TextPrimary,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            listOfNotNull(meta.releaseInfo, meta.imdbRating?.let { "★ $it" })
                                .takeIf { it.isNotEmpty() }
                                ?.joinToString(" · ")
                                ?.let {
                                    Text(
                                        text = it,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = CinemaColors.TextSecondary,
                                    )
                                }
                        }
                    }
                }
                LaunchedEffect(catalog.stableId, addon?.stableId) {
                    if (addon == null) return@LaunchedEffect
                    loadingContent = true
                    metas = client.catalog(addon, catalog).orEmpty()
                    loadingContent = false
                }
            }

            selectedAddon != null -> {
                val addon = selectedAddon!!
                LazyColumn(
                    contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x2),
                    verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x1),
                ) {
                    if (addon.catalogs.isEmpty()) {
                        item {
                            Text(
                                text = "This add-on lists no catalogs.",
                                style = MaterialTheme.typography.bodyMedium,
                                color = CinemaColors.TextSecondary,
                            )
                        }
                    }
                    items(addon.catalogs, key = { it.stableId }) { catalog ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { selectedCatalog = catalog }
                                .padding(vertical = CinemaSpacing.x3),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = catalog.name?.takeIf { it.isNotBlank() } ?: catalog.id,
                                style = MaterialTheme.typography.bodyMedium,
                                color = CinemaColors.TextPrimary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }

            else -> LazyColumn(
                contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x2),
                verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
            ) {
                item(key = "add") {
                    Column(verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x1)) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            OutlinedTextField(
                                value = draftUrl,
                                onValueChange = { draftUrl = it; addError = false },
                                singleLine = true,
                                placeholder = { Text("https://addon.example.com/manifest.json") },
                                modifier = Modifier.weight(1f),
                            )
                            Button(
                                onClick = {
                                    val normalized = StremioProtocol.normalizeManifestUrl(draftUrl)
                                    if (normalized == null) {
                                        addError = true
                                    } else {
                                        val baseUrl = normalized.removeSuffix("/manifest.json")
                                        scope.launch {
                                            app.updateSettings { settings ->
                                                if (settings.stremioAddonUrls.any { StremioProtocol.normalizeManifestUrl(it) == normalized }) {
                                                    settings
                                                } else {
                                                    settings.copy(stremioAddonUrls = settings.stremioAddonUrls + baseUrl)
                                                }
                                            }
                                            draftUrl = ""
                                        }
                                    }
                                },
                            ) { Text("Add") }
                        }
                        if (addError) {
                            Text(
                                text = "Enter an http:// or https:// add-on URL.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.error,
                            )
                        }
                    }
                }
                if (skipped > 0) {
                    item(key = "skipped") {
                        Text(
                            text = "$skipped add-on${if (skipped == 1) "" else "s"} skipped (unreachable or invalid).",
                            style = MaterialTheme.typography.bodySmall,
                            color = CinemaColors.TextSecondary,
                        )
                    }
                }
                items(manifests, key = { it.stableId }) { manifest ->
                    Surface(
                        onClick = { selectedAddon = manifest },
                        shape = RoundedCornerShape(14.dp),
                        color = CinemaColors.Surface,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            modifier = Modifier.padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = manifest.displayName,
                                    style = MaterialTheme.typography.titleSmall,
                                    color = CinemaColors.TextPrimary,
                                )
                                Text(
                                    text = "${manifest.catalogs.size} catalog${if (manifest.catalogs.size == 1) "" else "s"} · ${manifest.baseUrl}",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = CinemaColors.TextSecondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            TextButton(
                                onClick = {
                                    scope.launch {
                                        app.updateSettings { settings ->
                                            settings.copy(
                                                stremioAddonUrls = settings.stremioAddonUrls.filterNot {
                                                    StremioProtocol.normalizeManifestUrl(it)?.removeSuffix("/manifest.json") == manifest.baseUrl
                                                },
                                            )
                                        }
                                    }
                                },
                            ) { Text("Remove") }
                        }
                    }
                }
                if (manifests.isEmpty() && !loading) {
                    item(key = "empty") {
                        Text(
                            text = "No add-ons loaded. Add a manifest URL above.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = CinemaColors.TextSecondary,
                        )
                    }
                }
            }
        }
    }
}
