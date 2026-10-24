package com.ayush8311.habit.domain

import androidx.annotation.DrawableRes
import com.ayush8311.habit.R
import kotlin.math.pow
import kotlin.math.roundToInt

/** Habit icons and colours, ported from src/lib/habitOptions.js. Ids are stored data: never rename. */
object HabitOptions {
    data class IconOption(val id: String, val label: String, @DrawableRes val res: Int)

    val ICONS = listOf(
        IconOption("sunrise", "Sunrise", R.drawable.ic_sunrise),
        IconOption("dumbbell", "Workout", R.drawable.ic_dumbbell),
        IconOption("book", "Book", R.drawable.ic_book_open),
        IconOption("list", "Checklist", R.drawable.ic_list_checks),
        IconOption("laptop", "Laptop", R.drawable.ic_laptop),
        IconOption("notebook", "Notebook", R.drawable.ic_notebook_pen),
        IconOption("moon", "Moon", R.drawable.ic_moon),
        IconOption("water", "Water", R.drawable.ic_droplets),
        IconOption("walk", "Walk", R.drawable.ic_footprints),
        IconOption("apple", "Nutrition", R.drawable.ic_apple),
        IconOption("leaf", "Leaf", R.drawable.ic_leaf),
        IconOption("brain", "Mind", R.drawable.ic_brain),
        IconOption("music", "Music", R.drawable.ic_music),
        IconOption("heart", "Heart", R.drawable.ic_heart),
        IconOption("coffee", "Coffee", R.drawable.ic_coffee),
        IconOption("bike", "Cycling", R.drawable.ic_bike),
    )
    private val iconsById = ICONS.associateBy { it.id }

    const val DEFAULT_ICON = "leaf"
    const val DEFAULT_COLOR = "sage"
    const val MAX_NAME = 40

    fun isIcon(id: String?): Boolean = id != null && id in iconsById
    @DrawableRes
    fun iconRes(id: String): Int = (iconsById[id] ?: iconsById.getValue(DEFAULT_ICON)).res

    val PRESET_COLORS = linkedMapOf(
        "sage" to "#5B9A70",
        "ocean" to "#4F7EA8",
        "clay" to "#BC7656",
        "amber" to "#B58C3C",
        "plum" to "#8A6DA6",
        "rose" to "#B46A7B",
        "slate" to "#6B7480",
    )

    /** Picker order: greens, warm tones, cool tones, then neutrals. The value is what gets saved. */
    val SWATCHES = listOf(
        "sage" to "Sage", "#3f7a52" to "Forest green", "#7c8450" to "Olive", "amber" to "Amber",
        "clay" to "Terracotta", "rose" to "Dusty rose", "plum" to "Plum", "#9384bd" to "Lavender",
        "ocean" to "Muted blue", "slate" to "Slate", "#8a8379" to "Stone", "#4f5258" to "Charcoal",
    )

    private val hexPattern = Regex("^#[0-9a-f]{6}$")

    fun normalizeHex(input: String?): String? {
        var value = (input ?: "").trim().removePrefix("#").lowercase()
        if (Regex("^[0-9a-f]{3}$").matches(value)) value = value.map { "$it$it" }.joinToString("")
        return if (Regex("^[0-9a-f]{6}$").matches(value)) "#$value" else null
    }

    fun isPreset(value: String?) = value != null && value in PRESET_COLORS
    fun normalizeColor(value: String?): String = when {
        isPreset(value) -> value!!
        else -> normalizeHex(value) ?: DEFAULT_COLOR
    }

    fun baseHex(value: String): String =
        PRESET_COLORS[value] ?: (if (hexPattern.matches(value)) value else PRESET_COLORS.getValue(DEFAULT_COLOR))

    // ── Palette ──

    data class Palette(val base: Long, val soft: Long, val ink: Long, val on: Long, val darkSoft: Long, val darkInk: Long)

    private fun rgb(hex: String) = listOf(1, 3, 5).map { hex.substring(it, it + 2).toInt(16).toDouble() }
    private fun toHex(rgb: List<Double>) = "#" + rgb.joinToString("") { it.roundToInt().coerceIn(0, 255).toString(16).padStart(2, '0') }
    private fun mix(hex: String, target: String, amount: Double): String {
        val a = rgb(hex)
        val b = rgb(target)
        return toHex(a.indices.map { a[it] + (b[it] - a[it]) * amount })
    }

    private fun luminance(hex: String): Double {
        val (r, g, b) = rgb(hex).map {
            val c = it / 255
            if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        }
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    fun contrast(a: String, b: String): Double {
        val (light, dark) = listOf(luminance(a), luminance(b)).sortedDescending()
        return (light + 0.05) / (dark + 0.05)
    }

    private fun argb(hex: String): Long = 0xFF000000 or hex.removePrefix("#").toLong(16)

    private val cache = HashMap<String, Palette>()

    /** The habit's colour plus tints derived so any custom colour stays readable. */
    fun palette(value: String): Palette = synchronized(cache) {
        val base = baseHex(value)
        cache.getOrPut(base) {
            val ink0 = "#1d1d1f"
            val soft = mix(base, "#ffffff", 0.86)
            var ink = base
            var amount = 0.1
            while (contrast(ink, soft) < 3 && amount <= 0.8) {
                ink = mix(base, ink0, amount)
                amount += 0.1
            }
            val on = if (contrast("#ffffff", base) >= 2.4) "#ffffff" else ink0
            Palette(
                base = argb(base),
                soft = argb(soft),
                ink = argb(ink),
                on = argb(on),
                // Dark theme (tokens.css): tint and ink re-derived for charcoal surfaces.
                darkSoft = argb(mix("#1f2220", base, 0.24)),
                darkInk = argb(mix("#f4f3ee", base, 0.55)),
            )
        }
    }

    // ── Emoji ──

    /** One emoji (incl. ZWJ sequences, flags, skin tones), or null. */
    fun firstEmoji(text: String?): String? {
        if (text.isNullOrBlank()) return null
        val iterator = java.text.BreakIterator.getCharacterInstance()
        val trimmed = text.trim()
        iterator.setText(trimmed)
        var start = iterator.first()
        var end = iterator.next()
        while (end != java.text.BreakIterator.DONE) {
            val grapheme = trimmed.substring(start, end)
            if (isPictographic(grapheme)) return grapheme
            start = end
            end = iterator.next()
        }
        return null
    }

    private fun isPictographic(grapheme: String): Boolean {
        val cp = grapheme.codePointAt(0)
        return Character.getType(cp) == Character.OTHER_SYMBOL.toInt() && cp > 0x2000 ||
            cp in 0x1F1E6..0x1F1FF || grapheme.contains('⃣') || cp in 0x1F300..0x1FAFF || cp in 0x2600..0x27BF
    }

    fun isEmoji(value: String?): Boolean = value != null && value.length <= 32 && firstEmoji(value) == value
}
