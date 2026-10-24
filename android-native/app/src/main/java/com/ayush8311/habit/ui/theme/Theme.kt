package com.ayush8311.habit.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.domain.Theme

/** MINK's colour tokens (src/styles/tokens.css), light and dark. */
@Immutable
data class MinkColors(
    val dark: Boolean,
    val bg: Color,
    val surface: Color,
    val surfaceMuted: Color,
    val fill: Color,
    val fillStrong: Color,
    val text: Color,
    val text2: Color,
    val text3: Color,
    val border: Color,
    val borderStrong: Color,
    val accent: Color,
    val accentPressed: Color,
    val accentSoft: Color,
    val accentText: Color,
    val onAccent: Color,
    val warm: Color,
    val warningBg: Color,
    val warningText: Color,
    val danger: Color,
    val dangerSoft: Color,
    val priorityLow: Color,
    val priorityLowSoft: Color,
    val priorityMedium: Color,
    val priorityMediumSoft: Color,
    val priorityHigh: Color,
    val priorityHighSoft: Color,
    val backdrop: Color,
    val segmentThumb: Color,
    val chartBar: Color,
    val chartTrack: Color,
    val shadow: Color,
)

val LightColors = MinkColors(
    dark = false,
    bg = Color(0xFFF6F5F1),
    surface = Color(0xFFFFFFFF),
    surfaceMuted = Color(0xFFFAF9F6),
    fill = Color(0xFFF0EFEA),
    fillStrong = Color(0xFFE6E5DF),
    text = Color(0xFF1D1D1F),
    text2 = Color(0xFF6E6E73),
    text3 = Color(0xFFA1A1A6),
    border = Color(0x141D1D1F),
    borderStrong = Color(0x241D1D1F),
    accent = Color(0xFF4A9466),
    accentPressed = Color(0xFF36734D),
    accentSoft = Color(0xFFE4F0E7),
    accentText = Color(0xFF2F6B45),
    onAccent = Color(0xFFFFFFFF),
    warm = Color(0xFFC0843A),
    warningBg = Color(0xFFF8EFE2),
    warningText = Color(0xFF7C5420),
    danger = Color(0xFFC2463A),
    dangerSoft = Color(0xFFFBEEEC),
    priorityLow = Color(0xFF3F6C8F),
    priorityLowSoft = Color(0xFFEAF1FA),
    priorityMedium = Color(0xFF8A6410),
    priorityMediumSoft = Color(0xFFFBF3D5),
    priorityHigh = Color(0xFFB0493A),
    priorityHighSoft = Color(0xFFFBE9E6),
    backdrop = Color(0x421D1D1F),
    segmentThumb = Color(0xFFFFFFFF),
    chartBar = Color(0xFF9FCBAC),
    chartTrack = Color(0xFFF2F1EC),
    shadow = Color(0xFF1D1D1F),
)

val DarkColors = MinkColors(
    dark = true,
    bg = Color(0xFF161816),
    surface = Color(0xFF1F2220),
    surfaceMuted = Color(0xFF1B1D1B),
    fill = Color(0xFF2A2D2A),
    fillStrong = Color(0xFF343834),
    text = Color(0xFFECEBE6),
    text2 = Color(0xFFA3A6A0),
    text3 = Color(0xFF7D817A),
    border = Color(0x13FFFFFF),
    borderStrong = Color(0x21FFFFFF),
    accent = Color(0xFF4A9466),
    accentPressed = Color(0xFF3F855A),
    accentSoft = Color(0xFF22382A),
    accentText = Color(0xFF8FCCA3),
    onAccent = Color(0xFFFFFFFF),
    warm = Color(0xFFD29A52),
    warningBg = Color(0xFF3A2F22),
    warningText = Color(0xFFE8C48F),
    danger = Color(0xFFE2766A),
    dangerSoft = Color(0xFF3B2522),
    priorityLow = Color(0xFF8FB3D6),
    priorityLowSoft = Color(0xFF1C2735),
    priorityMedium = Color(0xFFDCB45F),
    priorityMediumSoft = Color(0xFF322B15),
    priorityHigh = Color(0xFFEC8F80),
    priorityHighSoft = Color(0xFF3A2220),
    backdrop = Color(0x80000000),
    segmentThumb = Color(0xFF3B3F3B),
    chartBar = Color(0xFF3F6B4E),
    chartTrack = Color(0xFF262926),
    shadow = Color(0xFF000000),
)

val LocalMinkColors = staticCompositionLocalOf { LightColors }

object Mink {
    val colors: MinkColors @Composable get() = LocalMinkColors.current
}

/** Type scale (tokens.css), in sp so it follows the user's font size. */
object MinkType {
    val eyebrow = TextStyle(fontSize = 13.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.04.em)
    val screenTitle = TextStyle(fontSize = 30.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.03).em, lineHeight = 34.sp)
    val sectionTitle = TextStyle(fontSize = 13.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.04.em)
    val rowTitle = TextStyle(fontSize = 16.sp, fontWeight = FontWeight.Medium, letterSpacing = (-0.015).em)
    val rowMeta = TextStyle(fontSize = 13.sp)
    val body = TextStyle(fontSize = 15.sp, letterSpacing = (-0.01).em)
    val bodySmall = TextStyle(fontSize = 14.sp, letterSpacing = (-0.01).em)
    val caption = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
    val button = TextStyle(fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
    val buttonSmall = TextStyle(fontSize = 14.sp, fontWeight = FontWeight.Medium)
    val sheetTitle = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.02).em)
    val listCardName = TextStyle(fontSize = 19.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.022).em, lineHeight = 23.sp)
}

@Composable
fun resolveDark(theme: Theme): Boolean = when (theme) {
    Theme.LIGHT -> false
    Theme.DARK -> true
    Theme.SYSTEM -> isSystemInDarkTheme()
}

@Composable
fun MinkTheme(dark: Boolean, content: @Composable () -> Unit) {
    val colors = if (dark) DarkColors else LightColors
    val scheme = if (dark) {
        darkColorScheme(
            primary = colors.accent, onPrimary = colors.onAccent, background = colors.bg, surface = colors.surface,
            onSurface = colors.text, onBackground = colors.text, surfaceVariant = colors.fill, outline = colors.borderStrong,
            error = colors.danger, surfaceContainerLow = colors.surface, surfaceContainer = colors.surface,
            surfaceContainerHigh = colors.surface, surfaceContainerHighest = colors.fill, secondaryContainer = colors.accentSoft,
        )
    } else {
        lightColorScheme(
            primary = colors.accent, onPrimary = colors.onAccent, background = colors.bg, surface = colors.surface,
            onSurface = colors.text, onBackground = colors.text, surfaceVariant = colors.fill, outline = colors.borderStrong,
            error = colors.danger, surfaceContainerLow = colors.surface, surfaceContainer = colors.surface,
            surfaceContainerHigh = colors.surface, surfaceContainerHighest = colors.fill, secondaryContainer = colors.accentSoft,
        )
    }
    CompositionLocalProvider(LocalMinkColors provides colors) {
        MaterialTheme(colorScheme = scheme, content = content)
    }
}
