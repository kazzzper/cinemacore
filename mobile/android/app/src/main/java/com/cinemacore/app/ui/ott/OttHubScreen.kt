package com.cinemacore.app.ui.ott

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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.cinemacore.app.domain.Section
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.Rail
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.CancellationException

/**
 * T-068: one row per streaming service the catalogue exposes. Services with no
 * titles are hidden by the repository, and a failed row is skipped rather than
 * failing the screen.
 */
@Composable
fun OttHubScreen(
    app: CinemacoreViewModel,
    onBack: () -> Unit,
    onOpenDetail: (Subject) -> Unit,
    modifier: Modifier = Modifier,
) {
    var rows by remember(app.repositoryGeneration) { mutableStateOf<List<Section>>(emptyList()) }
    var loading by remember(app.repositoryGeneration) { mutableStateOf(true) }
    var failed by remember(app.repositoryGeneration) { mutableStateOf(false) }

    LaunchedEffect(app.repositoryGeneration) {
        loading = true
        failed = false
        try {
            rows = app.repository.ott()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            failed = true
        } finally {
            loading = false
        }
    }

    Column(modifier = modifier.fillMaxSize()) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = CinemaSpacing.x2, vertical = CinemaSpacing.x1),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = onBack) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = "Back",
                    tint = CinemaColors.TextPrimary,
                )
            }
            Text(
                text = "OTT Hub",
                style = MaterialTheme.typography.titleLarge,
                color = CinemaColors.TextPrimary,
            )
        }
        when {
            loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }

            failed -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    text = "Streaming services could not be loaded.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = CinemaColors.TextSecondary,
                )
            }

            rows.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    text = "No streaming services are available for this source.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = CinemaColors.TextSecondary,
                )
            }

            else -> LazyColumn(
                contentPadding = PaddingValues(bottom = CinemaSpacing.x8),
                verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x4),
            ) {
                items(rows, key = { it.title }) { section ->
                    Rail(section = section, onSubjectClick = onOpenDetail)
                }
            }
        }
    }
}
