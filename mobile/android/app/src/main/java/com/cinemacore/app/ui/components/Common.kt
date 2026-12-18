package com.cinemacore.app.ui.components

import android.provider.Settings
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.painter.ColorPainter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import coil.compose.AsyncImage
import com.cinemacore.app.R
import coil.request.ImageRequest
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.LoadState
import com.cinemacore.app.domain.Section
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaShape
import com.cinemacore.app.ui.theme.CinemaSpacing

/** Coil-backed image with a deterministic placeholder, never a blank hole. */
@Composable
fun RemoteImage(
    url: String?,
    modifier: Modifier = Modifier,
    contentDescription: String? = null,
    contentScale: ContentScale = ContentScale.Crop,
    crossfade: Boolean = false,
) {
    val context = LocalContext.current
    val normalized = remember(url) {
        url?.takeIf { it.isNotBlank() }?.let {
            if (it.startsWith("//")) "https:$it" else it
        }
    }
    val placeholder = remember { ColorPainter(CinemaColors.PosterPlaceholder) }
    val request = remember(context, normalized, crossfade) {
        ImageRequest.Builder(context)
            .data(normalized)
            // Cards are 112-132dp wide; decoding a full-resolution poster into a
            // rail cell is the decode cost behind an always-loading grid.
            .size(360, 540)
            // Rail cells skip the fade: dozens of simultaneous transitions are
            // what made scrolling Home miss frames.
            .crossfade(crossfade)
            .build()
    }
    AsyncImage(
        model = request,
        contentDescription = contentDescription,
        modifier = modifier,
        contentScale = contentScale,
        placeholder = placeholder,
        error = placeholder,
        fallback = placeholder,
    )
}

@Composable
fun RatingBadge(text: String, modifier: Modifier = Modifier) {
    Row(
        modifier = modifier
            .clip(CircleShape)
            .background(CinemaColors.Background.copy(alpha = 0.74f))
            .padding(horizontal = 7.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        Icon(
            imageVector = Icons.Filled.Star,
            contentDescription = null,
            tint = CinemaColors.Accent,
            modifier = Modifier.size(11.dp),
        )
        Text(
            text = text,
            style = MaterialTheme.typography.labelSmall,
            color = CinemaColors.Accent,
        )
    }
}

@Composable
fun Chip(
    text: String,
    modifier: Modifier = Modifier,
    prominent: Boolean = false,
) {
    Text(
        text = text,
        style = MaterialTheme.typography.labelMedium,
        color = if (prominent) CinemaColors.Background else CinemaColors.TextSecondary,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier
            .clip(CircleShape)
            .background(if (prominent) CinemaColors.TextPrimary.copy(alpha = 0.94f) else Color.Transparent)
            .then(
                // An outline, not another filled chip: metadata should read as
                // classification, not as a row of buttons.
                if (prominent) Modifier else Modifier.border(1.dp, CinemaColors.Separator, CircleShape),
            )
            .padding(horizontal = 11.dp, vertical = 5.dp),
    )
}

/**
 * The Cinemacore glass mark, taken from the brand artwork.
 *
 * The same image the launcher icon is made from, so the splash, onboarding and
 * Settings can never drift from the installed icon.
 */
@Composable
fun BrandLogo(
    modifier: Modifier = Modifier,
    size: Dp = 96.dp,
) {
    androidx.compose.foundation.Image(
        painter = androidx.compose.ui.res.painterResource(R.drawable.brand_logo),
        contentDescription = null,
        contentScale = androidx.compose.ui.layout.ContentScale.Fit,
        modifier = modifier.size(size),
    )
}

@Composable
fun Wordmark(modifier: Modifier = Modifier) {
    Text(
        text = "CINEMACORE",
        style = MaterialTheme.typography.headlineMedium.copy(letterSpacing = 4.sp),
        color = CinemaColors.TextPrimary,
        maxLines = 1,
        overflow = TextOverflow.Clip,
        modifier = modifier,
    )
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(
        text = text,
        style = MaterialTheme.typography.titleLarge,
        color = CinemaColors.TextPrimary,
        modifier = modifier,
    )
}

@Composable
fun NoticeBanner(
    text: String,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(CinemaColors.SurfaceElevated.copy(alpha = 0.9f))
            .padding(horizontal = CinemaSpacing.x4, vertical = CinemaSpacing.x3),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
    ) {
        Box(
            Modifier
                .size(7.dp)
                .clip(CircleShape)
                .background(CinemaColors.Accent),
        )
        Text(
            text = text,
            style = MaterialTheme.typography.bodyMedium,
            color = CinemaColors.TextSecondary,
        )
    }
}

@Composable
fun PosterCard(
    subject: Subject,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    showTitle: Boolean = true,
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(CinemaShape.poster))
            .clickable(onClick = onClick),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(2f / 3f),
        ) {
            RemoteImage(
                url = subject.poster,
                modifier = Modifier.fillMaxSize(),
                contentDescription = subject.title,
            )
            subject.ratingLabel?.let {
                RatingBadge(
                    text = it,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(6.dp),
                )
            }
        }
        if (showTitle) {
            Text(
                text = subject.title,
                style = MaterialTheme.typography.titleSmall,
                color = CinemaColors.TextPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(top = 6.dp),
            )
        }
    }
}

@Composable
fun Rail(
    section: Section,
    onSubjectClick: (Subject) -> Unit,
    modifier: Modifier = Modifier,
) {
    if (section.items.isEmpty()) return
    Column(modifier = modifier.fillMaxWidth()) {
        SectionTitle(
            text = section.title,
            modifier = Modifier.padding(horizontal = CinemaSpacing.screenHorizontal),
        )
        Spacer(Modifier.height(CinemaSpacing.x3))
        LazyRow(
            contentPadding = PaddingValues(horizontal = CinemaSpacing.screenHorizontal),
            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
        ) {
            items(section.items, key = { it.id }) { subject ->
                PosterCard(
                    subject = subject,
                    onClick = { onSubjectClick(subject) },
                    modifier = Modifier.width(124.dp),
                )
            }
        }
    }
}

@Composable
fun PosterGrid(
    subjects: List<Subject>,
    onSubjectClick: (Subject) -> Unit,
    modifier: Modifier = Modifier,
    onRemove: ((Subject) -> Unit)? = null,
) {
    LazyVerticalGrid(
        columns = GridCells.Adaptive(minSize = 108.dp),
        modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(
            start = CinemaSpacing.screenHorizontal,
            end = CinemaSpacing.screenHorizontal,
            top = CinemaSpacing.x3,
            bottom = CinemaSpacing.x8,
        ),
        horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x4),
    ) {
        items(subjects, key = { it.id }) { subject ->
            Box {
                PosterCard(
                    subject = subject,
                    onClick = { onSubjectClick(subject) },
                    modifier = Modifier.fillMaxWidth(),
                )
                if (onRemove != null) {
                    // The visible button is 30 dp; the touch area is the 48 dp
                    // Android minimum, so removing from the grid is not fiddly.
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopStart)
                            .size(48.dp)
                            .clickable { onRemove(subject) },
                        contentAlignment = Alignment.TopStart,
                    ) {
                        Surface(
                            shape = CircleShape,
                            color = CinemaColors.Background.copy(alpha = 0.78f),
                            modifier = Modifier
                                .padding(6.dp)
                                .size(30.dp),
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(
                                    imageVector = Icons.Filled.Close,
                                    contentDescription = stringResource(R.string.watchlist_remove_action, subject.title),
                                    tint = CinemaColors.TextPrimary,
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun LoadingView(
    message: String = stringResource(R.string.state_loading),
    modifier: Modifier = Modifier,
) {
    Column(
        modifier = modifier.fillMaxSize(),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        CircularProgressIndicator(color = CinemaColors.Brand)
        Spacer(Modifier.height(CinemaSpacing.x4))
        Text(
            text = message,
            style = MaterialTheme.typography.bodyMedium,
            color = CinemaColors.TextSecondary,
        )
    }
}

@Composable
fun EmptyView(
    title: String,
    message: String,
    modifier: Modifier = Modifier,
) {
    EditorialEmptyPanel(
        title = title,
        message = message,
        icon = Icons.Filled.Star,
        modifier = modifier,
    )
}

/**
 * A locked screen asks the shell to open the region picker. Kept as a tiny
 * process-local stream so shared state views can offer "Change region" without
 * threading a navigation callback through every screen.
 */
object RegionSettingsRequest {
    val events = kotlinx.coroutines.flow.MutableSharedFlow<Unit>(extraBufferCapacity = 1)
}

/**
 * The offline state sends the viewer to the downloads that still work, without
 * threading a navigation callback through every screen.
 */
object DownloadsRequest {
    val events = kotlinx.coroutines.flow.MutableSharedFlow<Unit>(extraBufferCapacity = 1)
}

@Composable
fun ErrorView(
    error: CinemacoreError,
    onRetry: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    // "Couldn't load" tells the viewer nothing they can act on; the two failures
    // with an obvious cause get their own headline.
    val offline = error == CinemacoreError.Offline
    val title = when {
        error.requiresGate -> stringResource(R.string.state_locked)
        offline -> stringResource(R.string.state_offline)
        error == CinemacoreError.TimedOut -> stringResource(R.string.state_slow)
        else -> stringResource(R.string.state_load_failed)
    }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    EditorialEmptyPanel(
        title = title,
        message = if (offline) stringResource(R.string.state_offline_message) else error.userMessage,
        icon = Icons.Filled.Warning,
        modifier = modifier,
    ) {
        if (offline) {
            TextButton(onClick = { scope.launch { DownloadsRequest.events.emit(Unit) } }) {
                Text("Go to Downloads")
            }
        }
        if (error.requiresGate) {
            TextButton(onClick = { scope.launch { RegionSettingsRequest.events.emit(Unit) } }) {
                Text("Change region")
            }
        }
        if (onRetry != null && error.isRetryable) {
            TextButton(onClick = onRetry) { Text(stringResource(R.string.action_retry)) }
        }
    }
}

/**
 * One rendering path for every screen state. Keeping Empty distinct from a
 * loaded empty list is the point: a successful request with no rows must never
 * look like a successful catalogue.
 */
@Composable
fun <T> StateView(
    state: LoadState<T>,
    emptyTitle: String,
    emptyMessage: String,
    modifier: Modifier = Modifier,
    loadingMessage: String = stringResource(R.string.state_loading),
    loading: (@Composable () -> Unit)? = null,
    onRetry: (() -> Unit)? = null,
    content: @Composable (T) -> Unit,
) {
    when (state) {
        LoadState.Idle, LoadState.Loading -> Box(modifier.fillMaxSize()) {
            if (loading != null) {
                loading()
            } else {
                LoadingView(message = loadingMessage)
            }
            // A dead connection looks exactly like a slow one until something
            // says otherwise, and a bare spinner gives the viewer no way to
            // judge the wait or to bail out of it.
            SlowLoadNotice(
                onRetry = onRetry,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(CinemaSpacing.x4)
                    .padding(bottom = CinemaSpacing.x2),
            )
        }
        LoadState.Empty -> EmptyView(
            title = emptyTitle,
            message = emptyMessage,
            modifier = modifier,
        )
        is LoadState.Failed -> ErrorView(
            error = state.error,
            onRetry = onRetry,
            modifier = modifier,
        )
        is LoadState.Locked -> ErrorView(
            error = state.error,
            onRetry = null,
            modifier = modifier,
        )
        is LoadState.Loaded -> content(state.value)
    }
}

/** Hero scrim shared by the home hero and the detail header. */
val HeroScrim: Brush
    @Composable get() = Brush.verticalGradient(
        0.0f to Color.Transparent,
        0.55f to CinemaColors.Background.copy(alpha = 0.58f),
        1.0f to CinemaColors.Background,
    )


/**
 * Shimmering placeholder for the first paint of a screen.
 *
 * The sweep stops under "remove animations" so the accommodation matches the
 * platform setting instead of animating through it.
 */
@Composable
fun ShimmerBox(
    modifier: Modifier = Modifier,
    corner: Dp = 8.dp,
) {
    val shape = RoundedCornerShape(corner)
    if (rememberReduceMotion()) {
        Box(modifier.clip(shape).background(CinemaColors.PosterPlaceholder))
        return
    }
    val transition = rememberInfiniteTransition(label = "shimmer")
    val travel by transition.animateFloat(
        initialValue = -1f,
        targetValue = 2f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 1_250, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "shimmer-travel",
    )
    Box(
        modifier
            .clip(shape)
            .drawBehind {
                drawRect(
                    Brush.linearGradient(
                        colors = listOf(
                            CinemaColors.PosterPlaceholder,
                            CinemaColors.SurfaceElevated,
                            CinemaColors.PosterPlaceholder,
                        ),
                        start = Offset(travel * size.width, 0f),
                        end = Offset(travel * size.width + size.width, size.height),
                    ),
                )
            },
    )
}

/** The Home shape while the first page loads, mirroring the real rail layout. */
@Composable
fun HomeSkeleton(modifier: Modifier = Modifier) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(vertical = CinemaSpacing.x4),
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x6),
    ) {
        repeat(3) {
            Column(verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x3)) {
                ShimmerBox(
                    modifier = Modifier
                        .padding(horizontal = CinemaSpacing.x4)
                        .width(160.dp)
                        .height(22.dp),
                    corner = 6.dp,
                )
                Row(
                    modifier = Modifier.padding(horizontal = CinemaSpacing.x4),
                    horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
                ) {
                    repeat(5) {
                        ShimmerBox(
                            modifier = Modifier
                                .width(132.dp)
                                .aspectRatio(2f / 3f),
                            corner = 10.dp,
                        )
                    }
                }
            }
        }
    }
}

/** Appears under a load that has outlived a normal wait. */
@Composable
fun SlowLoadNotice(
    onRetry: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay(6_000)
        visible = true
    }
    AnimatedVisibility(
        visible = visible,
        modifier = modifier,
        enter = fadeIn(tween(200)),
    ) {
        Surface(
            shape = CircleShape,
            color = CinemaColors.SurfaceElevated.copy(alpha = 0.92f),
        ) {
            Row(
                modifier = Modifier.padding(
                    start = CinemaSpacing.x4,
                    end = if (onRetry != null) CinemaSpacing.x2 else CinemaSpacing.x4,
                    top = CinemaSpacing.x2,
                    bottom = CinemaSpacing.x2,
                ),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
            ) {
                CircularProgressIndicator(
                    modifier = Modifier.size(14.dp),
                    strokeWidth = 2.dp,
                    color = CinemaColors.TextSecondary,
                )
                Text(
                    text = stringResource(R.string.state_taking_longer),
                    style = MaterialTheme.typography.bodySmall,
                    color = CinemaColors.TextSecondary,
                )
                if (onRetry != null) {
                    TextButton(onClick = onRetry) {
                        Text(stringResource(R.string.action_retry))
                    }
                }
            }
        }
    }
}

/** True when the platform asks for no animation. */
@Composable
fun rememberReduceMotion(): Boolean {
    val context = LocalContext.current
    return remember(context) {
        Settings.Global.getFloat(
            context.contentResolver,
            Settings.Global.ANIMATOR_DURATION_SCALE,
            1f,
        ) == 0f
    }
}
