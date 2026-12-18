package com.cinemacore.app.ui.onboarding

import android.graphics.Color
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Subtitles
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color as UiColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.cinemacore.app.R
import com.cinemacore.app.domain.SourceMode
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.components.BrandLogo
import com.cinemacore.app.ui.components.Wordmark
import com.cinemacore.app.ui.components.rememberReduceMotion
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaShape
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.launch

/**
 * The first-run walkthrough: the brand, what the app does, and the one choice
 * that changes how it behaves — which catalogue it reads.
 *
 * Three pages, never more. The clip is the only motion and it is skippable from
 * the first frame; the source choice is the same switch the Source & Server Hub
 * exposes, so a viewer who leaves it alone lands on MovieBox Normal and can
 * change it later without hunting.
 */
@Composable
fun OnboardingScreen(
    app: CinemacoreViewModel,
    modifier: Modifier = Modifier,
) {
    val pager = rememberPagerState(pageCount = { PAGES })
    val scope = rememberCoroutineScope()
    var source by rememberSaveable {
        mutableStateOf(
            if (app.settings.sourceMode == SourceMode.STREAM_HYPE) {
                SourceMode.STREAM_HYPE
            } else {
                SourceMode.BUILT_IN
            },
        )
    }
    var finishing by rememberSaveable { mutableStateOf(false) }
    val lastPage = pager.currentPage == PAGES - 1

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(CinemaColors.Background)
            .windowInsetsPadding(WindowInsets.safeDrawing),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
            HorizontalPager(
                state = pager,
                modifier = Modifier.widthIn(max = 600.dp).fillMaxWidth().fillMaxHeight(),
            ) { page ->
                when (page) {
                    0 -> IntroPage()
                    1 -> HowItWorksPage()
                    else -> SourcePage(selected = source, onSelect = { source = it })
                }
            }
            if (!lastPage) {
                TextButton(
                    onClick = {
                        if (!finishing) {
                            finishing = true
                            app.completeOnboarding(source)
                        }
                    },
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(CinemaSpacing.x2),
                ) {
                    Text("Skip", color = CinemaColors.TextSecondary)
                }
            }
        }

        Footer(
            page = pager.currentPage,
            lastPage = lastPage,
            busy = finishing,
            onAdvance = {
                if (lastPage) {
                    if (!finishing) {
                        finishing = true
                        app.completeOnboarding(source)
                    }
                } else {
                    scope.launch {
                        pager.animateScrollToPage(pager.currentPage + 1)
                    }
                }
            },
        )
    }
}

@Composable
private fun IntroPage() {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = CinemaSpacing.x6)
            .padding(top = CinemaSpacing.x8, bottom = CinemaSpacing.x6),
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x5),
    ) {
        OnboardingVideo(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(CinemaShape.large)),
        )

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
        ) {
            BrandLogo(size = 44.dp)
            Wordmark(Modifier.weight(1f))
        }

        Text(
            text = "Your cinema, in one place.",
            style = MaterialTheme.typography.headlineLarge.copy(fontWeight = FontWeight.Black),
            color = CinemaColors.TextPrimary,
        )
        Text(
            text = "A catalogue, a player and an offline library that live on this device. " +
                "No account, no rooms, no noise.",
            style = MaterialTheme.typography.bodyLarge,
            color = CinemaColors.TextSecondary,
        )
    }
}

@Composable
private fun HowItWorksPage() {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = CinemaSpacing.x6)
            .padding(top = CinemaSpacing.x8, bottom = CinemaSpacing.x6),
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x6),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2)) {
            Text(
                text = "Built to be watched.",
                style = MaterialTheme.typography.headlineLarge.copy(fontWeight = FontWeight.Black),
                color = CinemaColors.TextPrimary,
            )
            Text(
                text = "Everything is one tap from the player.",
                style = MaterialTheme.typography.bodyLarge,
                color = CinemaColors.TextSecondary,
            )
        }

        Feature(Icons.Filled.PlayArrow, "Pick up where you stopped",
            "Every title remembers its position, and the next episode is one tap away.")
        Feature(Icons.Filled.Download, "Keep it offline",
            "Download an episode and it plays on a plane, with its captions.")
        Feature(Icons.Filled.Subtitles, "Subtitles that fit",
            "Provider and community tracks, with timing you can nudge.")
        Feature(Icons.Filled.Bookmark, "A shelf you own",
            "Your watchlist and history stay on this device.")
    }
}

@Composable
private fun SourcePage(selected: SourceMode, onSelect: (SourceMode) -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = CinemaSpacing.x6)
            .padding(top = CinemaSpacing.x8, bottom = CinemaSpacing.x6),
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x5),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x2)) {
            Text(
                text = "Choose your catalogue",
                style = MaterialTheme.typography.headlineLarge.copy(fontWeight = FontWeight.Black),
                color = CinemaColors.TextPrimary,
            )
            Text(
                text = "Two ways in. You can switch any time in Settings → Source & Server Hub.",
                style = MaterialTheme.typography.bodyLarge,
                color = CinemaColors.TextSecondary,
            )
        }

        Column(
            modifier = Modifier.selectableGroup(),
            verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
        ) {
            SourceOption(
                mode = SourceMode.BUILT_IN,
                title = "MovieBox Normal",
                detail = "Signed on the device, straight to MovieBox. Titles play in the player and can be downloaded.",
                icon = Icons.Filled.Bolt,
                recommended = true,
                selected = selected == SourceMode.BUILT_IN,
                onSelect = onSelect,
            )
            SourceOption(
                mode = SourceMode.STREAM_HYPE,
                title = "Stream Hype Web",
                detail = "A catalogue from TMDB. Titles open in the in-app web player and cannot be downloaded.",
                icon = Icons.Filled.Language,
                recommended = false,
                selected = selected == SourceMode.STREAM_HYPE,
                onSelect = onSelect,
            )
        }
    }
}

@Composable
private fun Footer(
    page: Int,
    lastPage: Boolean,
    busy: Boolean,
    onAdvance: () -> Unit,
) {
    Column(
        modifier = Modifier
            .widthIn(max = 600.dp)
            .fillMaxWidth()
            .padding(
                start = CinemaSpacing.x6,
                end = CinemaSpacing.x6,
                top = CinemaSpacing.x3,
                bottom = CinemaSpacing.x4,
            ),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x4),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2)) {
            repeat(PAGES) { index ->
                val width by animateDpAsState(
                    targetValue = if (index == page) 22.dp else 7.dp,
                    label = "dot",
                )
                Box(
                    Modifier
                        .width(width)
                        .height(7.dp)
                        .clip(CircleShape)
                        .background(
                            if (index == page) CinemaColors.Brand else CinemaColors.Separator,
                        ),
                )
            }
        }

        Button(
            onClick = onAdvance,
            enabled = !busy,
            colors = ButtonDefaults.buttonColors(containerColor = CinemaColors.Brand),
            shape = CircleShape,
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 52.dp),
        ) {
            Text(
                text = if (lastPage) "Start watching" else "Continue",
                style = MaterialTheme.typography.titleMedium,
            )
        }
    }
}

@Composable
private fun Feature(icon: ImageVector, title: String, detail: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x4),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Box(
            modifier = Modifier
                .size(44.dp)
                .clip(RoundedCornerShape(CinemaShape.medium))
                .background(CinemaColors.SurfaceElevated),
            contentAlignment = Alignment.Center,
        ) {
            Icon(icon, contentDescription = null, tint = CinemaColors.Brand)
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleMedium,
                color = CinemaColors.TextPrimary,
            )
            Text(
                text = detail,
                style = MaterialTheme.typography.bodyMedium,
                color = CinemaColors.TextSecondary,
            )
        }
    }
}

@Composable
private fun SourceOption(
    mode: SourceMode,
    title: String,
    detail: String,
    icon: ImageVector,
    recommended: Boolean,
    selected: Boolean,
    onSelect: (SourceMode) -> Unit,
) {
    val border = if (selected) CinemaColors.Brand else UiColor.White.copy(alpha = 0.08f)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(CinemaShape.medium))
            .background(if (selected) CinemaColors.SurfaceElevated else CinemaColors.Surface)
            // A selected radio still needs an exposed click action: TalkBack
            // and UI tests must be able to re-select the default card.
            .clickable(
                role = Role.RadioButton,
                onClick = { onSelect(mode) },
            )
            .semantics {
                this.selected = selected
                onClick(label = "Select $title") {
                    onSelect(mode)
                    true
                }
            }
            .padding(CinemaSpacing.x4),
        horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x3),
    ) {
        Box(
            modifier = Modifier
                .size(40.dp)
                .clip(RoundedCornerShape(CinemaShape.medium))
                .background(
                    if (selected) CinemaColors.Brand.copy(alpha = 0.16f) else CinemaColors.SurfaceElevated,
                ),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                icon,
                contentDescription = null,
                tint = if (selected) CinemaColors.Brand else CinemaColors.TextSecondary,
            )
        }

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(CinemaSpacing.x2),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.titleMedium,
                    color = CinemaColors.TextPrimary,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (recommended) {
                    Text(
                        text = "RECOMMENDED",
                        style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                        color = CinemaColors.Brand,
                    )
                }
            }
            Text(
                text = detail,
                style = MaterialTheme.typography.bodySmall,
                color = CinemaColors.TextSecondary,
            )
        }

        Icon(
            imageVector = if (selected) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked,
            contentDescription = null,
            tint = if (selected) CinemaColors.Brand else CinemaColors.Separator,
        )
    }
}

/**
 * The bundled clip, muted and auto-played once.
 *
 * Media3 is already in the app for the player, so the walkthrough does not add
 * a second video stack. "Remove animations" gets the assembled poster instead.
 */
@Composable
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
private fun OnboardingVideo(modifier: Modifier = Modifier) {
    if (rememberReduceMotion()) {
        Image(
            painter = painterResource(R.drawable.splash_poster),
            contentDescription = null,
            contentScale = ContentScale.Fit,
            modifier = modifier
                .fillMaxWidth()
                .background(CinemaColors.Black),
        )
        return
    }

    val context = LocalContext.current
    val player = remember {
        ExoPlayer.Builder(context).build().apply {
            volume = 0f
            repeatMode = Player.REPEAT_MODE_OFF
            setMediaItem(
                MediaItem.fromUri("android.resource://${context.packageName}/${R.raw.splash_intro}"),
            )
            prepare()
            playWhenReady = true
        }
    }
    DisposableEffect(player) {
        onDispose { player.release() }
    }
    AndroidView(
        factory = { ctx ->
            PlayerView(ctx).apply {
                useController = false
                resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                setShutterBackgroundColor(Color.TRANSPARENT)
                setBackgroundColor(Color.BLACK)
                this.player = player
            }
        },
        update = { view -> if (view.player !== player) view.player = player },
        modifier = modifier
            .fillMaxWidth()
            .aspectRatio(848f / 464f),
    )
}

private const val PAGES = 3
