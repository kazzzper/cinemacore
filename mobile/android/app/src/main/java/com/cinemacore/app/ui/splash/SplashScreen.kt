package com.cinemacore.app.ui.splash

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.cinemacore.app.R
import com.cinemacore.app.ui.components.CinemacoreMark
import com.cinemacore.app.ui.theme.CinemaColors
import kotlinx.coroutines.delay

/**
 * The hand-off from the system splash to content.
 *
 * Android 12+ owns the launch screen; before that the theme's window background
 * is the only one. This overlay keeps the seam invisible: the same mark sits in
 * the same place, on the same background, and leaves as soon as the catalogue
 * can render. It is a floor, not a display slot — no wordmark, tagline or
 * choreography, all of which only delayed the first screen.
 */
@Composable
fun SplashOverlay(
    isLoading: Boolean,
    content: @Composable () -> Unit,
) {
    var visible by rememberSaveable { mutableStateOf(true) }
    var minimumElapsed by rememberSaveable { mutableStateOf(false) }
    val label = stringResource(R.string.app_name)

    LaunchedEffect(Unit) {
        delay(MIN_VISIBLE_MS)
        minimumElapsed = true
    }
    LaunchedEffect(isLoading, minimumElapsed) {
        if (!isLoading && minimumElapsed) {
            delay(FADE_LEAD_MS)
            visible = false
        }
    }
    LaunchedEffect(Unit) {
        delay(MAX_VISIBLE_MS)
        visible = false
    }

    Box(Modifier.fillMaxSize()) {
        content()
        AnimatedVisibility(
            visible = visible,
            exit = fadeOut(animationSpec = tween(220)),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    // The catalogue boots behind the mark; without this, a
                    // launch tap would land on a screen the user cannot see.
                    .pointerInput(Unit) {
                        awaitPointerEventScope {
                            while (true) {
                                awaitPointerEvent().changes.forEach { it.consume() }
                            }
                        }
                    }
                    .background(CinemaColors.Background)
                    .semantics { contentDescription = label },
                contentAlignment = Alignment.Center,
            ) {
                CinemacoreMark(
                    size = 104.dp,
                    ringColor = CinemaColors.TextPrimary,
                    playColor = CinemaColors.Brand,
                )
            }
        }
    }
}

private const val MIN_VISIBLE_MS = 220L
private const val MAX_VISIBLE_MS = 4_000L
private const val FADE_LEAD_MS = 60L
