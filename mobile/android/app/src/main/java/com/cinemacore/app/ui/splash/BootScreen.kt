package com.cinemacore.app.ui.splash

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.cinemacore.app.ui.components.HomeSkeleton
import com.cinemacore.app.ui.components.SlowLoadNotice
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing

/**
 * What the app shows between the launch mark and the first real screen.
 *
 * The Home skeleton, not a blank canvas: the first paint is the shape of what
 * is coming, and a resolve that outlives a normal wait grows the retry notice
 * instead of shimmering forever. The catalogue keeps resolving underneath.
 */
@Composable
fun BootScreen(
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(CinemaColors.Background)
            .windowInsetsPadding(WindowInsets.safeDrawing),
    ) {
        HomeSkeleton()
        SlowLoadNotice(
            onRetry = onRetry,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(CinemaSpacing.x4)
                .padding(bottom = CinemaSpacing.x2),
        )
    }
}
