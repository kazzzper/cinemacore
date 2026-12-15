package com.cinemacore.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.theme.CinemaColors

/** Frosted micro-badge for quality, HDR, audio, or editorial tags (4K, HDR, SUB, NEW). */
@Composable
fun MetadataPill(
    text: String,
    modifier: Modifier = Modifier,
    accent: Color = CinemaColors.TextPrimary,
) {
    Text(
        text = text,
        style = MaterialTheme.typography.labelSmall.copy(
            fontWeight = FontWeight.Bold,
            letterSpacing = 0.8.sp,
        ),
        color = accent,
        modifier = modifier
            .clip(CircleShape)
            .background(CinemaColors.SurfaceElevated.copy(alpha = 0.85f))
            .border(0.75.dp, Color.White.copy(alpha = 0.14f), CircleShape)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    )
}

/** Netflix-style Top 10 poster card with oversized stroke-outlined rank numeral. */
@Composable
fun Top10PosterCard(
    subject: Subject,
    rank: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    posterWidth: Dp = 122.dp,
) {
    val posterHeight = posterWidth * 1.5f
    Box(
        modifier = modifier
            .width(posterWidth + 26.dp)
            .height(posterHeight),
        contentAlignment = Alignment.BottomStart,
    ) {
        PosterCard(
            subject = subject,
            onClick = onClick,
            showTitle = false,
            modifier = Modifier
                .padding(start = 26.dp)
                .width(posterWidth),
        )
        RankNumeral(
            rank = rank,
            modifier = Modifier.offset(y = 8.dp),
        )
    }
}

@Composable
private fun RankNumeral(
    rank: Int,
    modifier: Modifier = Modifier,
) {
    val label = rank.toString()
    val baseStyle = TextStyle(
        fontSize = 84.sp,
        fontWeight = FontWeight.Black,
        letterSpacing = (-2).sp,
    )
    Box(modifier = modifier) {
        Text(
            text = label,
            style = baseStyle.copy(
                drawStyle = Stroke(width = 6f, join = StrokeJoin.Round),
            ),
            color = Color.White.copy(alpha = 0.88f),
        )
        Text(
            text = label,
            style = baseStyle,
            color = CinemaColors.Background,
        )
    }
}

/** Netflix x Apple TV+ 16:9 landscape Continue Watching card with centered Play & progress track. */
@Composable
fun ContinueWatchingCard(
    subject: Subject,
    progress: Float,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    width: Dp = 236.dp,
    onMore: (() -> Unit)? = null,
) {
    val clamped = progress.coerceIn(0f, 1f)
    Column(
        modifier = modifier
            .width(width)
            .clickable(onClick = onClick),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(16f / 9f)
                .clip(RoundedCornerShape(12.dp))
                .border(0.75.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(12.dp)),
        ) {
            RemoteImage(
                url = subject.poster,
                contentDescription = subject.title,
                modifier = Modifier.fillMaxSize(),
            )
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0.35f to Color.Transparent,
                            1.0f to CinemaColors.Background.copy(alpha = 0.78f),
                        ),
                    ),
            )
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(CinemaColors.SurfaceElevated.copy(alpha = 0.72f))
                    .border(1.dp, Color.White.copy(alpha = 0.24f), CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Filled.PlayArrow,
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(22.dp),
                )
            }
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .height(3.dp)
                    .background(CinemaColors.Separator.copy(alpha = 0.85f)),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth(clamped)
                        .fillMaxHeight()
                        .background(CinemaColors.Brand),
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = subject.title,
                    style = MaterialTheme.typography.titleSmall,
                    color = CinemaColors.TextPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (!subtitle.isNullOrBlank()) {
                    Text(
                        text = subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = CinemaColors.TextSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            if (onMore != null) {
                IconButton(
                    onClick = onMore,
                    modifier = Modifier.size(40.dp),
                ) {
                    Icon(
                        imageVector = Icons.Filled.MoreVert,
                        contentDescription = "More options",
                        tint = CinemaColors.TextSecondary,
                    )
                }
            }
        }
    }
}

/** Apple TV+ wide 16:9 editorial spotlight card with hairline glass border & tracked eyebrow. */
@Composable
fun EditorialSpotlightCard(
    subject: Subject,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    eyebrow: String = "FEATURED",
    hook: String? = null,
    width: Dp = 300.dp,
) {
    Box(
        modifier = modifier
            .width(width)
            .aspectRatio(16f / 9f)
            .clip(RoundedCornerShape(14.dp))
            .border(0.75.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(14.dp))
            .clickable(onClick = onClick),
    ) {
        RemoteImage(
            url = subject.poster,
            contentDescription = subject.title,
            modifier = Modifier.fillMaxSize(),
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        0.0f to Color.Transparent,
                        0.45f to CinemaColors.Background.copy(alpha = 0.4f),
                        1.0f to CinemaColors.Background.copy(alpha = 0.92f),
                    ),
                ),
        )
        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                text = eyebrow.uppercase(),
                style = MaterialTheme.typography.labelSmall.copy(
                    fontWeight = FontWeight.Bold,
                    letterSpacing = 1.3.sp,
                ),
                color = CinemaColors.Accent,
            )
            Text(
                text = subject.title,
                style = MaterialTheme.typography.titleLarge,
                color = CinemaColors.TextPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (!hook.isNullOrBlank()) {
                Text(
                    text = hook,
                    style = MaterialTheme.typography.bodySmall,
                    color = CinemaColors.TextSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Cinematic editorial empty/error panel replacing bare system placeholders. */
@Composable
fun EditorialEmptyPanel(
    title: String,
    message: String?,
    icon: ImageVector,
    modifier: Modifier = Modifier,
    actions: @Composable () -> Unit = {},
) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = 24.dp, vertical = 32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            modifier = Modifier.size(112.dp),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.radialGradient(
                            colors = listOf(
                                CinemaColors.Brand.copy(alpha = 0.18f),
                                Color.Transparent,
                            ),
                        ),
                    ),
            )
            Box(
                modifier = Modifier
                    .size(64.dp)
                    .clip(CircleShape)
                    .background(CinemaColors.SurfaceElevated.copy(alpha = 0.9f))
                    .border(1.dp, Color.White.copy(alpha = 0.12f), CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = CinemaColors.TextPrimary,
                    modifier = Modifier.size(28.dp),
                )
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(
            text = title,
            style = MaterialTheme.typography.titleLarge,
            color = CinemaColors.TextPrimary,
            textAlign = TextAlign.Center,
        )
        if (!message.isNullOrBlank()) {
            Spacer(Modifier.height(6.dp))
            Text(
                text = message,
                style = MaterialTheme.typography.bodyMedium,
                color = CinemaColors.TextSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 320.dp),
            )
        }
        Spacer(Modifier.height(20.dp))
        Row(
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            actions()
        }
    }
}
