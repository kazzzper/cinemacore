package com.cinemacore.app.ui.person

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.cinemacore.app.R
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.LoadState
import com.cinemacore.app.domain.Person
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.PosterCard
import com.cinemacore.app.ui.components.RemoteImage
import com.cinemacore.app.ui.components.StateView
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.CancellationException

/** T-067: one cast member and the catalogue titles that credit them. */
@Composable
fun PersonScreen(
    app: CinemacoreViewModel,
    name: String,
    onBack: () -> Unit,
    onOpenDetail: (Subject) -> Unit,
    modifier: Modifier = Modifier,
) {
    var state: LoadState<Person> by remember(name, app.repositoryGeneration) {
        mutableStateOf(LoadState.Idle)
    }
    LaunchedEffect(name, app.repositoryGeneration) {
        state = LoadState.Loading
        state = try {
            val person = app.repository.person(name)
            if (person.titles.isEmpty()) LoadState.Empty else LoadState.Loaded(person)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            val typed = error as? CinemacoreError ?: CinemacoreError.Unknown(error.message)
            if (typed.requiresGate) LoadState.Locked(typed) else LoadState.Failed(typed)
        }
    }

    Column(modifier = modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = CinemaSpacing.x2, vertical = CinemaSpacing.x1),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = onBack) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = stringResource(R.string.action_back),
                    tint = CinemaColors.TextPrimary,
                )
            }
            Text(
                text = name,
                style = MaterialTheme.typography.titleLarge,
                color = CinemaColors.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        StateView(
            state = state,
            emptyTitle = "No titles yet",
            emptyMessage = "No titles in this catalogue credit this person.",
            modifier = Modifier.fillMaxSize(),
        ) { person ->
            LazyVerticalGrid(
                columns = GridCells.Adaptive(minSize = 112.dp),
                contentPadding = PaddingValues(
                    start = CinemaSpacing.screenHorizontal,
                    end = CinemaSpacing.screenHorizontal,
                    top = CinemaSpacing.x2,
                    bottom = CinemaSpacing.x8,
                ),
                horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
                verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x4),
            ) {
                item(span = { androidx.compose.foundation.lazy.grid.GridItemSpan(maxLineSpan) }) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
                    ) {
                        RemoteImage(
                            url = person.avatar,
                            modifier = Modifier
                                .size(64.dp)
                                .clip(CircleShape),
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                        )
                        Column {
                            Text(
                                text = person.name,
                                style = MaterialTheme.typography.titleMedium,
                                color = CinemaColors.TextPrimary,
                            )
                            person.role?.takeIf { it.isNotBlank() }?.let { role ->
                                Text(
                                    text = role,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = CinemaColors.TextSecondary,
                                )
                            }
                        }
                    }
                }
                items(person.titles, key = { it.id }) { subject ->
                    PosterCard(subject = subject, onClick = { onOpenDetail(subject) })
                }
            }
        }
    }
}
