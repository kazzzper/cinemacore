package com.cinemacore.app.ui.ranking

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.cinemacore.app.R
import com.cinemacore.app.domain.RankingCategory
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.RemoteImage
import com.cinemacore.app.ui.components.StateView
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaShape
import com.cinemacore.app.ui.theme.CinemaSpacing

/**
 * The source's own ranked list, drawn as numbered rows.
 *
 * The rank is the point of the screen, so it is the largest element on a row
 * and the poster sits against it: a grid of equal posters would throw the
 * ordering away.
 */
@Composable
fun RankingScreen(
    app: CinemacoreViewModel,
    onBack: () -> Unit,
    onOpenDetail: (Subject) -> Unit,
    modifier: Modifier = Modifier,
) {
    val viewModel: RankingViewModel = viewModel(
        key = "ranking-${app.repositoryGeneration}",
        factory = RankingViewModel.factory(app.repository),
    )
    LaunchedEffect(Unit) { viewModel.load() }

    Column(modifier = modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = CinemaSpacing.x2, vertical = CinemaSpacing.x2),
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
                text = stringResource(R.string.ranking_title),
                style = MaterialTheme.typography.headlineSmall,
                color = CinemaColors.TextPrimary,
                modifier = Modifier.padding(start = CinemaSpacing.x1),
            )
        }

        if (viewModel.categories.size > 1) {
            LazyRow(
                horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal),
                modifier = Modifier.padding(bottom = CinemaSpacing.x2),
            ) {
                items(viewModel.categories, key = { it.id }) { category ->
                    CategoryChip(
                        category = category,
                        selected = category.id == viewModel.selected,
                        onClick = { viewModel.select(category.id) },
                    )
                }
            }
        }

        StateView(
            state = viewModel.state,
            emptyTitle = stringResource(R.string.ranking_empty_title),
            emptyMessage = stringResource(R.string.ranking_empty_message),
            loadingMessage = stringResource(R.string.search_loading),
            onRetry = { viewModel.load() },
            modifier = Modifier.fillMaxSize(),
        ) { ranking ->
            LazyColumn(
                contentPadding = PaddingValues(
                    start = CinemaSpacing.screenHorizontal,
                    end = CinemaSpacing.screenHorizontal,
                    bottom = CinemaSpacing.x8,
                ),
                verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
            ) {
                items(ranking.items, key = { it.id }) { subject ->
                    val rank = ranking.items.indexOfFirst { it.id == subject.id } + 1
                    RankingRow(
                        rank = rank,
                        subject = subject,
                        onClick = { onOpenDetail(subject) },
                    )
                }
            }
        }
    }
}

@Composable
private fun CategoryChip(
    category: RankingCategory,
    selected: Boolean,
    onClick: () -> Unit,
) {
    Surface(
        onClick = onClick,
        modifier = Modifier.heightIn(min = 48.dp),
        shape = CircleShape,
        color = if (selected) CinemaColors.Brand else CinemaColors.SurfaceElevated,
        contentColor = if (selected) CinemaColors.Black else CinemaColors.TextPrimary,
        border = if (selected) null else BorderStroke(1.dp, CinemaColors.Separator),
    ) {
        Text(
            text = category.title,
            style = MaterialTheme.typography.labelMedium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(horizontal = CinemaSpacing.x3, vertical = CinemaSpacing.x2),
        )
    }
}

/** One numbered row: the numeral is drawn behind the poster's left edge. */
@Composable
private fun RankingRow(
    rank: Int,
    subject: Subject,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(CinemaShape.medium))
            .clickable(onClick = onClick)
            .padding(vertical = CinemaSpacing.x1),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .width(112.dp)
                .height(132.dp),
        ) {
            Text(
                text = rank.toString(),
                fontSize = 88.sp,
                fontWeight = FontWeight.Black,
                color = CinemaColors.TextPrimary.copy(alpha = 0.14f),
                maxLines = 1,
                modifier = Modifier.align(Alignment.CenterStart),
            )
            Box(
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .width(88.dp)
                    .height(132.dp)
                    .clip(RoundedCornerShape(CinemaShape.poster)),
            ) {
                RemoteImage(
                    url = subject.poster,
                    modifier = Modifier.fillMaxSize(),
                    contentDescription = subject.title,
                )
            }
        }

        Spacer(Modifier.width(CinemaSpacing.x3))

        Column(Modifier.weight(1f)) {
            Text(
                text = subject.title,
                style = MaterialTheme.typography.titleSmall,
                color = CinemaColors.TextPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            val meta = subject.ratingLabel
            if (meta != null) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = meta,
                    style = MaterialTheme.typography.labelSmall,
                    color = CinemaColors.TextSecondary,
                )
            }
        }

        Icon(
            imageVector = Icons.Filled.ChevronRight,
            contentDescription = null,
            tint = CinemaColors.TextSecondary,
        )
    }
}

