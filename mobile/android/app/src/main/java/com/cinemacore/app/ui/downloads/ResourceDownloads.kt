package com.cinemacore.app.ui.downloads

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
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
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.ResourceDetector
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

private data class ResourceHit(
    val id: String,
    val subject: Subject,
    val resource: ResourceDetector,
)

/**
 * Compact Downloads-screen entry point: opens a dialog where the user picks a
 * catalog title (or searches directly) instead of cluttering the local queue
 * with a 4-field form.
 */
@Composable
fun FindDownloadsPanel(app: CinemacoreViewModel) {
    if (!app.settings.resourceDetectorsEnabled) return
    var showDialog by remember { mutableStateOf(false) }

    Surface(
        onClick = { showDialog = true },
        shape = RoundedCornerShape(12.dp),
        color = CinemaColors.Surface,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x1),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .padding(horizontal = CinemaSpacing.x3),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "Find downloads",
                style = MaterialTheme.typography.titleSmall,
                color = CinemaColors.TextPrimary,
                modifier = Modifier.weight(1f),
            )
            Text(
                text = "\u203A",
                style = MaterialTheme.typography.titleMedium,
                color = CinemaColors.TextSecondary,
            )
        }
    }

    if (showDialog) {
        FindDownloadsDialog(app = app, onDismiss = { showDialog = false })
    }
}

/**
 * Dialog launched from Downloads: searches the catalog first so queued files
 * attach to a real Subject (poster, catalog ID, grouping), with a direct
 * fallback when no catalog match is found.
 */
@Composable
fun FindDownloadsDialog(
    app: CinemacoreViewModel,
    onDismiss: () -> Unit,
) {
    var query by remember { mutableStateOf("") }
    var catalogResults by remember { mutableStateOf<List<Subject>>(emptyList()) }
    var selectedSubject by remember { mutableStateOf<Subject?>(null) }
    var seasonText by remember { mutableStateOf("") }
    var episodeText by remember { mutableStateOf("") }
    var hits by remember { mutableStateOf<List<ResourceHit>>(emptyList()) }
    var searching by remember { mutableStateOf(false) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var emptyMessage by remember { mutableStateOf<String?>(null) }
    var statusMessage by remember { mutableStateOf<String?>(null) }
    var resolvingIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    val scope = rememberCoroutineScope()

    fun loadForSubject(subject: Subject) {
        scope.launch {
            searching = true
            errorMessage = null
            emptyMessage = null
            statusMessage = null
            hits = emptyList()
            try {
                val found = app.findResources(
                    title = subject.title,
                    year = subject.year,
                    season = seasonText.toIntOrNull(),
                    episode = episodeText.toIntOrNull(),
                )
                hits = found.map { ResourceHit(it.resourceId, subject, it) }
                if (hits.isEmpty()) {
                    emptyMessage = "No download files found for \"${subject.title}\"."
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Throwable) {
                errorMessage = resourceErrorMessage(error)
            } finally {
                searching = false
            }
        }
    }

    fun searchDirect(trimmed: String) {
        scope.launch {
            searching = true
            errorMessage = null
            emptyMessage = null
            hits = emptyList()
            try {
                val found = app.findResources(title = trimmed)
                hits = found.map { resource ->
                    ResourceHit(
                        id = resource.resourceId,
                        subject = Subject(
                            id = "resource:${resource.resourceId}",
                            title = trimmed,
                            kind = if ((resource.season ?: 0) > 0) "series" else "movie",
                        ),
                        resource = resource,
                    )
                }
                if (hits.isEmpty()) {
                    emptyMessage = "No download files found for \"$trimmed\"."
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Throwable) {
                errorMessage = resourceErrorMessage(error)
            } finally {
                searching = false
            }
        }
    }

    fun searchCatalog() {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return
        scope.launch {
            searching = true
            errorMessage = null
            emptyMessage = null
            statusMessage = null
            selectedSubject = null
            hits = emptyList()
            try {
                val matches = app.repository.search(trimmed)
                catalogResults = matches
                if (matches.isEmpty()) {
                    searching = false
                    searchDirect(trimmed)
                    return@launch
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Throwable) {
                catalogResults = emptyList()
                searching = false
                searchDirect(trimmed)
                return@launch
            }
            searching = false
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Find downloads") },
        text = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 420.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
            ) {
                Text(
                    text = "Files come from a third-party site. They may be slow or unavailable.",
                    style = MaterialTheme.typography.labelSmall,
                    color = CinemaColors.TextSecondary,
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { query = it },
                        placeholder = { Text("Movie or show title") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    Button(
                        onClick = ::searchCatalog,
                        enabled = query.isNotBlank() && !searching,
                    ) {
                        Text("Search")
                    }
                }
                selectedSubject?.let { subject ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = subject.title,
                                style = MaterialTheme.typography.titleSmall,
                                color = CinemaColors.TextPrimary,
                            )
                            subject.year?.takeIf { it > 0 }?.let { year ->
                                Text(
                                    text = year.toString(),
                                    style = MaterialTheme.typography.labelSmall,
                                    color = CinemaColors.TextSecondary,
                                )
                            }
                        }
                        TextButton(
                            onClick = {
                                selectedSubject = null
                                hits = emptyList()
                                errorMessage = null
                                emptyMessage = null
                            },
                        ) {
                            Text("Change")
                        }
                    }
                    if (subject.isSeries) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            OutlinedTextField(
                                value = seasonText,
                                onValueChange = { seasonText = it.filter(Char::isDigit) },
                                placeholder = { Text("Season") },
                                singleLine = true,
                                modifier = Modifier.weight(1f),
                            )
                            OutlinedTextField(
                                value = episodeText,
                                onValueChange = { episodeText = it.filter(Char::isDigit) },
                                placeholder = { Text("Episode") },
                                singleLine = true,
                                modifier = Modifier.weight(1f),
                            )
                            TextButton(
                                onClick = { loadForSubject(subject) },
                                enabled = !searching,
                            ) {
                                Text("Find")
                            }
                        }
                    }
                }
                if (selectedSubject == null && catalogResults.isNotEmpty()) {
                    Text(
                        text = "Pick a title",
                        style = MaterialTheme.typography.labelMedium,
                        color = CinemaColors.TextSecondary,
                    )
                    catalogResults.take(6).forEach { subject ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    selectedSubject = subject
                                    seasonText = ""
                                    episodeText = ""
                                    loadForSubject(subject)
                                }
                                .padding(vertical = CinemaSpacing.x1),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = subject.title,
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = CinemaColors.TextPrimary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                val subtitle = buildList {
                                    subject.year?.takeIf { it > 0 }?.let { add(it.toString()) }
                                    add(if (subject.isSeries) "Series" else "Movie")
                                }.joinToString(" \u00B7 ")
                                Text(
                                    text = subtitle,
                                    style = MaterialTheme.typography.labelSmall,
                                    color = CinemaColors.TextSecondary,
                                )
                            }
                            Text("\u203A", color = CinemaColors.TextSecondary)
                        }
                    }
                }
                if (searching) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                    ) {
                        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
                        Text(
                            text = "Searching download sources\u2026",
                            style = MaterialTheme.typography.labelSmall,
                            color = CinemaColors.TextSecondary,
                        )
                    }
                }
                errorMessage?.let { err ->
                    Text(
                        text = err,
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.error,
                    )
                    TextButton(
                        onClick = {
                            val subject = selectedSubject
                            if (subject != null) loadForSubject(subject) else searchDirect(query.trim())
                        },
                    ) {
                        Text("Retry")
                    }
                }
                statusMessage?.let {
                    Text(
                        text = it,
                        style = MaterialTheme.typography.labelSmall,
                        color = CinemaColors.TextSecondary,
                    )
                }
                hits.forEach { hit ->
                    ResourceRow(
                        hit = hit,
                        showTitle = false,
                        resolving = hit.id in resolvingIds,
                        onDownload = {
                            scope.launch {
                                resolvingIds = resolvingIds + hit.id
                                try {
                                    statusMessage = app.downloadDetectedResource(
                                        subject = hit.subject,
                                        resource = hit.resource,
                                    ).message
                                } finally {
                                    resolvingIds = resolvingIds - hit.id
                                }
                            }
                        },
                    )
                }
                emptyMessage?.takeIf { hits.isEmpty() && !searching && errorMessage == null }?.let {
                    Text(
                        text = it,
                        style = MaterialTheme.typography.labelSmall,
                        color = CinemaColors.TextSecondary,
                    )
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Done") }
        },
    )
}

/**
 * Detail-screen dialog: runs detectors for the exact Subject (title, year,
 * poster, optional season/episode) so queued downloads belong to the real title.
 */
@Composable
fun SubjectDownloadsDialog(
    app: CinemacoreViewModel,
    subject: Subject,
    season: Int? = null,
    episode: Int? = null,
    onDismiss: () -> Unit,
) {
    var hits by remember { mutableStateOf<List<ResourceHit>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var statusMessage by remember { mutableStateOf<String?>(null) }
    var resolvingIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var retryTick by remember { mutableStateOf(0) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(subject.id, season, episode, retryTick) {
        loading = true
        errorMessage = null
        try {
            val found = app.findResources(
                title = subject.title,
                year = subject.year,
                season = season,
                episode = episode,
            )
            hits = found.map { ResourceHit(it.resourceId, subject, it) }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Throwable) {
            errorMessage = resourceErrorMessage(error)
        } finally {
            loading = false
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Find downloads") },
        text = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 380.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
            ) {
                Text(
                    text = "Files come from a third-party site. They may be slow or unavailable.",
                    style = MaterialTheme.typography.labelSmall,
                    color = CinemaColors.TextSecondary,
                )
                statusMessage?.let {
                    Text(
                        text = it,
                        style = MaterialTheme.typography.labelSmall,
                        color = CinemaColors.TextSecondary,
                    )
                }
                when {
                    loading -> Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                    ) {
                        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
                        Text(
                            text = "Searching download sources\u2026",
                            style = MaterialTheme.typography.labelSmall,
                            color = CinemaColors.TextSecondary,
                        )
                    }
                    errorMessage != null -> {
                        Text(
                            text = errorMessage.orEmpty(),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.error,
                        )
                        TextButton(onClick = { retryTick++ }) { Text("Retry") }
                    }
                    hits.isEmpty() -> Text(
                        text = "No download files found for \"${subject.title}\".",
                        style = MaterialTheme.typography.labelSmall,
                        color = CinemaColors.TextSecondary,
                    )
                    else -> hits.forEach { hit ->
                        ResourceRow(
                            hit = hit,
                            showTitle = false,
                            resolving = hit.id in resolvingIds,
                            onDownload = {
                                scope.launch {
                                    resolvingIds = resolvingIds + hit.id
                                    try {
                                        statusMessage = app.downloadDetectedResource(
                                            subject = hit.subject,
                                            resource = hit.resource,
                                        ).message
                                    } finally {
                                        resolvingIds = resolvingIds - hit.id
                                    }
                                }
                            },
                        )
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Done") }
        },
    )
}

/**
 * Search screen block: opt-in instead of auto-firing up to 3x(1+5) requests on
 * every search. Hidden when the setting is off or there are no results.
 */
@Composable
fun SearchDownloadsBlock(
    app: CinemacoreViewModel,
    subjects: List<Subject>,
    modifier: Modifier = Modifier,
) {
    val enabled = app.settings.resourceDetectorsEnabled
    if (!enabled || subjects.isEmpty()) return

    val subjectKey = subjects.take(3).map { it.id }
    var requested by remember(subjectKey) { mutableStateOf(false) }
    var loading by remember(subjectKey) { mutableStateOf(false) }
    var hits by remember(subjectKey) { mutableStateOf<List<ResourceHit>>(emptyList()) }
    var errorMessage by remember(subjectKey) { mutableStateOf<String?>(null) }
    var statusMessage by remember(subjectKey) { mutableStateOf<String?>(null) }
    var resolvingIds by remember(subjectKey) { mutableStateOf<Set<String>>(emptySet()) }
    val scope = rememberCoroutineScope()

    fun load() {
        scope.launch {
            requested = true
            loading = true
            errorMessage = null
            statusMessage = null
            val found = mutableListOf<ResourceHit>()
            var firstError: Throwable? = null
            for (subject in subjects.take(3)) {
                try {
                    val resources = app.findResources(subject.title, subject.year)
                    resources.take(3).forEach { resource ->
                        found += ResourceHit(resource.resourceId, subject, resource)
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (error: Throwable) {
                    if (firstError == null) firstError = error
                }
            }
            hits = found
            if (hits.isEmpty() && firstError != null) {
                errorMessage = resourceErrorMessage(firstError)
            }
            loading = false
        }
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x2),
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x1),
    ) {
        if (!requested) {
            OutlinedButton(
                onClick = ::load,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text("Find downloads for top results")
            }
        } else {
            Text(
                text = "Downloads",
                style = MaterialTheme.typography.titleMedium,
                color = CinemaColors.TextPrimary,
            )
            if (loading) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                ) {
                    CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
                    Text(
                        text = "Searching download sources\u2026",
                        style = MaterialTheme.typography.labelSmall,
                        color = CinemaColors.TextSecondary,
                    )
                }
            }
            errorMessage?.let {
                Text(
                    text = it,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
            statusMessage?.let {
                Text(
                    text = it,
                    style = MaterialTheme.typography.labelSmall,
                    color = CinemaColors.TextSecondary,
                )
            }
            if (!loading && hits.isEmpty() && errorMessage == null) {
                Text(
                    text = "No download files found for these results.",
                    style = MaterialTheme.typography.labelSmall,
                    color = CinemaColors.TextSecondary,
                )
            }
            hits.take(6).forEach { hit ->
                ResourceRow(
                    hit = hit,
                    showTitle = true,
                    resolving = hit.id in resolvingIds,
                    onDownload = {
                        scope.launch {
                            resolvingIds = resolvingIds + hit.id
                            try {
                                statusMessage = app.downloadDetectedResource(
                                    subject = hit.subject,
                                    resource = hit.resource,
                                ).message
                            } finally {
                                resolvingIds = resolvingIds - hit.id
                            }
                        }
                    },
                )
            }
        }
    }
}

@Composable
private fun ResourceRow(
    hit: ResourceHit,
    showTitle: Boolean,
    resolving: Boolean,
    onDownload: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = CinemaSpacing.x1),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            if (showTitle) {
                Text(
                    text = hit.subject.title,
                    style = MaterialTheme.typography.titleSmall,
                    color = CinemaColors.TextPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Text(
                text = hit.resource.name,
                style = MaterialTheme.typography.bodyMedium,
                color = CinemaColors.TextPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = resourceMeta(hit.resource),
                style = MaterialTheme.typography.labelSmall,
                color = CinemaColors.TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Spacer(Modifier.width(CinemaSpacing.x2))
        TextButton(onClick = onDownload, enabled = !resolving) {
            if (resolving) {
                CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
            } else {
                Text("Download")
            }
        }
    }
}

private fun resourceMeta(resource: ResourceDetector): String {
    val parts = buildList {
        resource.quality?.takeIf { it.isNotBlank() }?.let { add(it) }
        resource.size?.takeIf { it.isNotBlank() }?.let { add(it) }
        val season = resource.season ?: 0
        val episode = resource.episode ?: 0
        if (season > 0 && episode > 0) {
            add("S${season}E$episode")
        } else if (season > 0) {
            add("S$season")
        }
    }
    return parts.ifEmpty { listOf(resource.provider ?: "Download") }.joinToString(" \u00B7 ")
}

private fun resourceErrorMessage(error: Throwable): String =
    (error as? CinemacoreError)?.userMessage ?: "Could not search for downloads. Try again."
