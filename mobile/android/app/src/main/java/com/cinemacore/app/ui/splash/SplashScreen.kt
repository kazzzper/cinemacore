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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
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
 * the same place, on the same background, and leaves on its own timing.
 *
 * A floor, not a display slot, and not a gate: the catalogue and the first-run
 * walkthrough resolve behind the mark, so a slow network can never hold it up.
 */
@Composable
fun SplashOverlay(content: @Composable () -> Unit) {
    var visible by rememberSaveable { mutableStateOf(true) }
    val label = stringResource(R.string.app_name)

    LaunchedEffect(Unit) {
        delay(SHOW_MS)
        visible = false
    }

    Box(Modifier.fillMaxSize()) {
        content()
        AnimatedVisibility(
            visible = visible,
            exit = fadeOut(animationSpec = tween(FADE_MS)),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    // A launch tap must not land on a screen the viewer cannot
                    // see yet.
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

private const val SHOW_MS = 320L
private const val FADE_MS = 220
