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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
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
 * Downloads section entry: search a title (with optional year and episode) and
 * queue the files a resource detector finds. Off by default; the screen only
 * shows this when the setting is on.
 */
@Composable
fun FindDownloadsPanel(app: CinemacoreViewModel) {
    if (!app.settings.resourceDetectorsEnabled) return
    var expanded by remember { mutableStateOf(false) }
    var title by remember { mutableStateOf("") }
    var year by remember { mutableStateOf("") }
    var season by remember { mutableStateOf("") }
    var episode by remember { mutableStateOf("") }
    var hits by remember { mutableStateOf<List<ResourceHit>>(emptyList()) }
    var message by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x1),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { expanded = !expanded }
                .padding(vertical = CinemaSpacing.x2),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "Find downloads",
                style = MaterialTheme.typography.titleSmall,
                color = CinemaColors.TextPrimary,
                modifier = Modifier.weight(1f),
            )
            Text(
                text = if (expanded) "\u25B4" else "\u25BE",
                color = CinemaColors.TextSecondary,
            )
        }
        if (expanded) {
            Text(
                text = "Files come from a third-party site. They may be slow or unavailable.",
                style = MaterialTheme.typography.labelSmall,
                color = CinemaColors.TextSecondary,
            )
            Spacer(Modifier.height(CinemaSpacing.x2))
            OutlinedTextField(
                value = title,
                onValueChange = { title = it },
                placeholder = { Text("Title") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
            ) {
                OutlinedTextField(
                    value = year,
                    onValueChange = { year = it.filter(Char::isDigit) },
                    placeholder = { Text("Year") },
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = season,
                    onValueChange = { season = it.filter(Char::isDigit) },
                    placeholder = { Text("Season") },
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = episode,
                    onValueChange = { episode = it.filter(Char::isDigit) },
                    placeholder = { Text("Episode") },
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
            }
            Spacer(Modifier.height(CinemaSpacing.x2))
            Button(
                onClick = {
                    val query = title.trim()
                    if (query.isEmpty()) return@Button
                    scope.launch {
                        busy = true
                        message = null
                        val seasonNumber = season.toIntOrNull()
                        val found = try {
                            app.findResources(
                                title = query,
                                year = year.toIntOrNull(),
                                season = seasonNumber,
                                episode = episode.toIntOrNull(),
                            )
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (error: Throwable) {
                            message = (error as? CinemacoreError)?.userMessage
                                ?: "Could not search for downloads."
                            emptyList()
                        }
                        hits = found.map { resource ->
                            ResourceHit(
                                id = resource.resourceId,
                                subject = Subject(
                                    id = "resource:${resource.resourceId}",
                                    title = query,
                                    kind = if ((seasonNumber ?: 0) > 0) "series" else "movie",
                                ),
                                resource = resource,
                            )
                        }
                        if (hits.isEmpty() && message == null) {
                            message = "No download files found for this title."
                        }
                        busy = false
                    }
                },
                enabled = title.isNotBlank() && !busy,
            ) {
                Text(if (busy) "Working\u2026" else "Find")
            }
            message?.let {
                Spacer(Modifier.height(CinemaSpacing.x1))
                Text(
                    text = it,
                    style = MaterialTheme.typography.labelSmall,
                    color = CinemaColors.TextSecondary,
                )
            }
            if (hits.isNotEmpty()) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 260.dp)
                        .verticalScroll(rememberScrollState()),
                ) {
                    hits.forEach { hit ->
                        ResourceRow(
                            hit = hit,
                            showTitle = false,
                            busy = busy,
                            onDownload = {
                                scope.launch {
                                    busy = true
                                    message = app.downloadDetectedResource(
                                        subject = hit.subject,
                                        resource = hit.resource,
                                    ).message
                                    busy = false
                                }
                            },
                        )
                    }
                }
            }
            Spacer(Modifier.height(CinemaSpacing.x2))
        }
    }
}

/**
 * Search screen block: runs detectors for the top results and shows the files
 * they find. Hidden when the setting is off or nothing matches.
 */
@Composable
fun SearchDownloadsBlock(
    app: CinemacoreViewModel,
    subjects: List<Subject>,
    modifier: Modifier = Modifier,
) {
    val enabled = app.settings.resourceDetectorsEnabled
    var hits by remember { mutableStateOf<List<ResourceHit>>(emptyList()) }
    var message by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(enabled, subjects.take(3).map { it.id }) {
        if (!enabled) {
            hits = emptyList()
            return@LaunchedEffect
        }
        val found = mutableListOf<ResourceHit>()
        for (subject in subjects.take(3)) {
            val resources = try {
                app.findResources(subject.title, subject.year)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Throwable) {
                emptyList()
            }
            resources.take(3).forEach { resource ->
                found += ResourceHit(resource.resourceId, subject, resource)
            }
        }
        hits = found
        message = null
    }

    if (hits.isEmpty()) return
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x2),
    ) {
        Text(
            text = "Downloads",
            style = MaterialTheme.typography.titleMedium,
            color = CinemaColors.TextPrimary,
        )
        message?.let {
            Text(
                text = it,
                style = MaterialTheme.typography.labelSmall,
                color = CinemaColors.TextSecondary,
            )
        }
        hits.take(6).forEach { hit ->
            ResourceRow(
                hit = hit,
                showTitle = true,
                busy = busy,
                onDownload = {
                    scope.launch {
                        busy = true
                        message = app.downloadDetectedResource(
                            subject = hit.subject,
                            resource = hit.resource,
                        ).message
                        busy = false
                    }
                },
            )
        }
    }
}

@Composable
private fun ResourceRow(
    hit: ResourceHit,
    showTitle: Boolean,
    busy: Boolean,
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
        TextButton(onClick = onDownload, enabled = !busy) {
            Text("Download")
        }
    }
}

private fun resourceMeta(resource: ResourceDetector): String {
    val parts = buildList {
        resource.quality?.takeIf { it.isNotBlank() }?.let { add(it) }
        resource.size?.takeIf { it.isNotBlank() }?.let { add(it) }
        val season = resource.season ?: 0
        val episode = resource.episode ?: 0
        if (season > 0 && episode > 0) add("S${season}E$episode")
    }
    return parts.ifEmpty { listOf(resource.provider ?: "Download") }.joinToString(" \u00B7 ")
}
