package com.cinemacore.app.ui.theme

import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Cinematic Obsidian. These are the only literal colours outside the theme.
 * The brand is dark-only: the source design's "light" palette is byte-identical
 * to its dark palette, so an invented light theme would not be the brand.
 */
object CinemaColors {
    val Background = Color(0xFF0A0B0F)
    val Surface = Color(0xFF14171F)
    val SurfaceElevated = Color(0xFF1E232D)
    val Brand = Color(0xFFE50914)
    val BrandPressed = Color(0xFFB20710)
    val Accent = Color(0xFFE7B46A)
    val TextPrimary = Color(0xFFF5F2EC)
    val TextSecondary = Color(0xFFA6AAB6)
    val Separator = Color(0xFF2A2D36)
    val PosterPlaceholder = Color(0xFF1F222A)
    val Success = Color(0xFF34C759)
    val Black = Color(0xFF000000)
}

object CinemaSpacing {
    val hairline: Dp = 1.dp
    val x1: Dp = 4.dp
    val x2: Dp = 8.dp
    val x3: Dp = 12.dp
    val x4: Dp = 16.dp
    val x5: Dp = 20.dp
    val x6: Dp = 24.dp
    val x8: Dp = 32.dp
    val screenHorizontal: Dp = 16.dp
}

object CinemaShape {
    val small: Dp = 8.dp
    val medium: Dp = 12.dp
    val large: Dp = 18.dp
    val poster: Dp = 10.dp
}

private val CinemacoreScheme = darkColorScheme(
    primary = CinemaColors.Brand,
    onPrimary = CinemaColors.TextPrimary,
    primaryContainer = CinemaColors.BrandPressed,
    onPrimaryContainer = CinemaColors.TextPrimary,
    secondary = CinemaColors.Accent,
    onSecondary = CinemaColors.Background,
    tertiary = CinemaColors.TextSecondary,
    background = CinemaColors.Background,
    onBackground = CinemaColors.TextPrimary,
    surface = CinemaColors.Surface,
    onSurface = CinemaColors.TextPrimary,
    surfaceVariant = CinemaColors.SurfaceElevated,
    onSurfaceVariant = CinemaColors.TextSecondary,
    surfaceContainer = CinemaColors.Surface,
    surfaceContainerHigh = CinemaColors.SurfaceElevated,
    surfaceContainerHighest = CinemaColors.SurfaceElevated,
    outline = CinemaColors.Separator,
    outlineVariant = CinemaColors.Separator,
    error = CinemaColors.Brand,
    onError = CinemaColors.TextPrimary,
)

private val CinemacoreTypography = Typography(
    displayLarge = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.Black,
        fontSize = 48.sp,
        letterSpacing = 4.sp,
    ),
    // Display and section titles are serif on purpose: an editorial, film
    // programme voice. Running text, controls and metadata stay sans.
    headlineLarge = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.Bold,
        fontSize = 32.sp,
        lineHeight = 38.sp,
    ),
    headlineMedium = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.Bold,
        fontSize = 26.sp,
        lineHeight = 32.sp,
    ),
    titleLarge = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 21.sp,
        lineHeight = 27.sp,
    ),
    titleMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 17.sp,
        lineHeight = 23.sp,
    ),
    titleSmall = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 15.sp,
        lineHeight = 20.sp,
    ),
    bodyLarge = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Normal,
        fontSize = 16.sp,
        lineHeight = 24.sp,
    ),
    bodyMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Normal,
        fontSize = 14.sp,
        lineHeight = 20.sp,
    ),
    labelLarge = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 14.sp,
        lineHeight = 20.sp,
    ),
    labelMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Medium,
        fontSize = 12.sp,
        lineHeight = 16.sp,
    ),
    labelSmall = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Bold,
        fontSize = 11.sp,
        lineHeight = 14.sp,
        letterSpacing = 0.4.sp,
    ),
)

/**
 * The canvas every screen sits on.
 *
 * One near-black base with a faint projector wash at the top and a cooler
 * fall-off at the bottom. Deliberately almost invisible: it stops the app
 * reading as a flat rectangle without competing with poster art. No screen
 * paints its own second gradient.
 */
@Composable
fun CinemaBackground(modifier: Modifier = Modifier) {
    Box(
        modifier
            .fillMaxSize()
            .background(CinemaColors.Background)
            .drawBehind {
                drawRect(
                    Brush.radialGradient(
                        colors = listOf(CinemaColors.Accent.copy(alpha = 0.10f), Color.Transparent),
                        center = Offset(size.width / 2f, -size.height * 0.18f),
                        radius = size.width * 1.35f,
                    ),
                )
                drawRect(
                    Brush.radialGradient(
                        colors = listOf(CinemaColors.Brand.copy(alpha = 0.055f), Color.Transparent),
                        center = Offset(size.width * 0.05f, size.height * 0.95f),
                        radius = size.width,
                    ),
                )
            },
    )
}

@Composable
fun CinemacoreTheme(content: @Composable () -> Unit) {
    // The design has no light variant. Reading the system setting keeps the
    // call site honest if that ever changes without silently switching now.
    isSystemInDarkTheme()
    MaterialTheme(
        colorScheme = CinemacoreScheme,
        typography = CinemacoreTypography,
        content = content,
    )
}
