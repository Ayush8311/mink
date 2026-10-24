package com.ayush8311.habit.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitOptions
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType
import kotlin.math.roundToInt

val CardShape = RoundedCornerShape(20.dp)

/** Stroke icon from the lucide set (res/drawable/ic_*.xml). */
@Composable
fun MinkIcon(@DrawableRes res: Int, tint: Color, size: Dp = 20.dp, modifier: Modifier = Modifier, description: String? = null) {
    Icon(painterResource(res), contentDescription = description, tint = tint, modifier = modifier.size(size))
}

/** The .m-card surface: white (charcoal in dark), hairline border, soft shadow. */
fun Modifier.minkCard(colors: com.ayush8311.habit.ui.theme.MinkColors, shape: androidx.compose.ui.graphics.Shape = CardShape): Modifier =
    this
        .shadow(if (colors.dark) 1.dp else 2.dp, shape, ambientColor = colors.shadow.copy(alpha = 0.08f), spotColor = colors.shadow.copy(alpha = 0.10f))
        .background(colors.surface, shape)
        .border(BorderStroke(1.dp, colors.border), shape)
        .clip(shape)

@Composable
fun MinkCard(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val colors = Mink.colors
    Box(modifier.minkCard(colors)) { content() }
}

/** Where a row sits in a card made of separate lazy-list items. */
enum class GroupPosition { SINGLE, TOP, MIDDLE, BOTTOM;
    companion object {
        fun of(index: Int, count: Int) = when {
            count == 1 -> SINGLE
            index == 0 -> TOP
            index == count - 1 -> BOTTOM
            else -> MIDDLE
        }
    }
}

/**
 * One row of a card that is split across lazy-list items (so long lists stay
 * virtualised): rounded corners only at the card's ends, the border drawn only on
 * the card's outline, and a hairline separator above every row but the first.
 */
fun Modifier.groupedCard(
    position: GroupPosition,
    colors: com.ayush8311.habit.ui.theme.MinkColors,
    background: Color = colors.surface,
    separatorInset: Dp = 0.dp,
): Modifier {
    val r = 20.dp
    val shape = when (position) {
        GroupPosition.SINGLE -> RoundedCornerShape(r)
        GroupPosition.TOP -> RoundedCornerShape(topStart = r, topEnd = r)
        GroupPosition.MIDDLE -> RoundedCornerShape(0.dp)
        GroupPosition.BOTTOM -> RoundedCornerShape(bottomStart = r, bottomEnd = r)
    }
    return this
        .background(background, shape)
        .drawBehind {
            val stroke = 1.dp.toPx()
            val half = stroke / 2
            val radius = r.toPx()
            val w = size.width
            val h = size.height
            val d = radius * 2
            val color = colors.border
            when (position) {
                GroupPosition.SINGLE -> drawRoundRect(color, Offset(half, half), Size(w - stroke, h - stroke), CornerRadius(radius - half), style = Stroke(stroke))
                GroupPosition.TOP -> drawPath(Path().apply {
                    moveTo(half, h)
                    arcTo(androidx.compose.ui.geometry.Rect(half, half, half + d, half + d), 180f, 90f, false)
                    arcTo(androidx.compose.ui.geometry.Rect(w - half - d, half, w - half, half + d), 270f, 90f, false)
                    lineTo(w - half, h)
                }, color, style = Stroke(stroke))
                GroupPosition.MIDDLE -> {
                    drawLine(color, Offset(half, 0f), Offset(half, h), stroke)
                    drawLine(color, Offset(w - half, 0f), Offset(w - half, h), stroke)
                }
                GroupPosition.BOTTOM -> drawPath(Path().apply {
                    moveTo(half, 0f)
                    arcTo(androidx.compose.ui.geometry.Rect(half, h - half - d, half + d, h - half), 180f, -90f, false)
                    arcTo(androidx.compose.ui.geometry.Rect(w - half - d, h - half - d, w - half, h - half), 90f, -90f, false)
                    lineTo(w - half, 0f)
                }, color, style = Stroke(stroke))
            }
        }
        // The separator is drawn over the row's content, which paints its own background.
        .drawWithContent {
            drawContent()
            if (position == GroupPosition.MIDDLE || position == GroupPosition.BOTTOM) {
                drawRect(colors.borderStrong, topLeft = Offset(separatorInset.toPx(), 0f), size = Size(size.width - separatorInset.toPx(), 0.5.dp.toPx()))
            }
        }
        .clip(shape)
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: @Composable (RowScope.() -> Unit)? = null) {
    val colors = Mink.colors
    Row(modifier.fillMaxWidth().padding(start = 4.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(
            text.uppercase(),
            style = MinkType.sectionTitle,
            color = colors.text2,
            modifier = Modifier.weight(1f).semantics { heading() },
        )
        trailing?.invoke(this)
    }
}

/** Large-title screen header (ScreenHeader.jsx). */
@Composable
fun ScreenHeader(
    title: String,
    modifier: Modifier = Modifier,
    eyebrow: String? = null,
    actions: (@Composable RowScope.() -> Unit)? = null,
) {
    val colors = Mink.colors
    Column(modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 12.dp, bottom = 12.dp)) {
        if (eyebrow != null) {
            Text(eyebrow.uppercase(), style = MinkType.eyebrow, color = colors.text2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                title,
                style = MinkType.screenTitle,
                color = colors.text,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            if (actions != null) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically, content = actions)
        }
    }
}

enum class ButtonVariant { PRIMARY, SECONDARY, GHOST, TERTIARY, DANGER, DANGER_GHOST }

/** Every text button is a pill (Button.css); roles differ by colour, never shape. */
@Composable
fun PillButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    variant: ButtonVariant = ButtonVariant.PRIMARY,
    @DrawableRes icon: Int? = null,
    small: Boolean = false,
    enabled: Boolean = true,
) {
    val colors = Mink.colors
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, tween(150), label = "press")
    val (bg, fg) = when (variant) {
        ButtonVariant.PRIMARY -> (if (pressed) colors.accentPressed else colors.accent) to colors.onAccent
        ButtonVariant.SECONDARY -> colors.fill to colors.text
        ButtonVariant.GHOST -> (if (pressed) colors.fill else Color.Transparent) to colors.text2
        ButtonVariant.TERTIARY -> (if (pressed) colors.accentSoft else Color.Transparent) to colors.accentText
        ButtonVariant.DANGER -> colors.danger to colors.onAccent
        ButtonVariant.DANGER_GHOST -> (if (pressed) colors.dangerSoft else Color.Transparent) to colors.danger
    }
    val style = if (variant == ButtonVariant.TERTIARY) MinkType.button else MinkType.buttonSmall.copy(fontWeight = if (variant == ButtonVariant.PRIMARY) FontWeight.SemiBold else FontWeight.Medium)
    Row(
        modifier
            .scale(scale)
            .heightIn(min = if (small) 40.dp else 44.dp)
            .clip(CircleShape)
            .background(bg.copy(alpha = if (enabled) bg.alpha else bg.alpha * 0.4f))
            .clickable(interaction, indication = null, enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = if (small) 14.dp else 18.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) MinkIcon(icon, fg.copy(alpha = if (enabled) 1f else 0.4f), size = if (small) 16.dp else 18.dp)
        Text(text, style = style, color = fg.copy(alpha = if (enabled) 1f else 0.4f), maxLines = 1)
    }
}

enum class IconButtonVariant { GHOST, SURFACE, PRIMARY }

@Composable
fun CircleIconButton(
    @DrawableRes icon: Int,
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    variant: IconButtonVariant = IconButtonVariant.GHOST,
    size: Dp = 44.dp,
    iconSize: Dp = 20.dp,
) {
    val colors = Mink.colors
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.94f else 1f, tween(150), label = "press")
    val (bg, fg) = when (variant) {
        IconButtonVariant.GHOST -> (if (pressed) colors.fill else Color.Transparent) to colors.text2
        IconButtonVariant.SURFACE -> (if (pressed) colors.fill else colors.surface) to colors.text
        IconButtonVariant.PRIMARY -> colors.accent to colors.onAccent
    }
    Box(
        modifier
            .scale(scale)
            .size(size)
            .then(if (variant == IconButtonVariant.SURFACE) Modifier.shadow(2.dp, CircleShape, ambientColor = colors.shadow.copy(alpha = 0.1f), spotColor = colors.shadow.copy(alpha = 0.12f)) else Modifier)
            .clip(CircleShape)
            .background(bg)
            .clickable(interaction, indication = null, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        MinkIcon(icon, fg, iconSize)
    }
}

/** A pill-shaped segmented control with a sliding thumb (SegmentedControl.jsx). */
@Composable
fun <T> SegmentedControl(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 36.dp,
) {
    val colors = Mink.colors
    val index = options.indexOfFirst { it.first == selected }.coerceAtLeast(0)
    val animated by animateFloatAsState(index.toFloat(), tween(200, easing = FastOutSlowInEasing), label = "thumb")
    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .height(height + 4.dp)
            .clip(CircleShape)
            .background(colors.fill)
            .padding(2.dp),
    ) {
        val segment = maxWidth / options.size
        Box(
            Modifier
                .offset(x = segment * animated)
                .width(segment)
                .fillMaxHeight()
                .shadow(1.dp, CircleShape, ambientColor = colors.shadow.copy(alpha = 0.1f), spotColor = colors.shadow.copy(alpha = 0.1f))
                .background(colors.segmentThumb, CircleShape),
        )
        Row(Modifier.fillMaxWidth().fillMaxHeight()) {
            options.forEachIndexed { i, (value, label) ->
                val textColor by animateColorAsState(if (i == index) colors.text else colors.text2, tween(150), label = "seg")
                Box(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .clip(CircleShape)
                        .clickable(role = Role.RadioButton, onClick = { onSelect(value) })
                        .semantics { contentDescription = "$label${if (i == index) ", selected" else ""}" },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(label, style = TextStyle(fontSize = 13.sp, fontWeight = FontWeight.Medium), color = textColor, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 6.dp))
                }
            }
        }
    }
}

/** Activity-ring style progress (ProgressRing.jsx). `value` is 0–1 or null. */
@Composable
fun ProgressRing(value: Double?, size: Dp, stroke: Dp, modifier: Modifier = Modifier, valueStyle: TextStyle = TextStyle(fontSize = 22.sp, fontWeight = FontWeight.SemiBold)) {
    val colors = Mink.colors
    val target = (value ?: 0.0).toFloat().coerceIn(0f, 1f)
    val progress by animateFloatAsState(target, tween(320, easing = FastOutSlowInEasing), label = "ring")
    val percent = value?.let { (it * 100).roundToInt() }
    Box(
        modifier
            .size(size)
            .semantics { contentDescription = if (percent == null) "No completion data yet" else "$percent% complete" }
            .drawBehind {
                val strokePx = stroke.toPx()
                val inset = strokePx / 2
                val arcSize = Size(this.size.width - strokePx, this.size.height - strokePx)
                drawArc(colors.accentSoft, 0f, 360f, false, Offset(inset, inset), arcSize, style = Stroke(strokePx))
                if (progress > 0.001f) {
                    drawArc(colors.accent, -90f, 360f * progress, false, Offset(inset, inset), arcSize, style = Stroke(strokePx, cap = StrokeCap.Round))
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        if (percent == null) {
            Text("—", style = valueStyle, color = colors.text)
        } else {
            Row(verticalAlignment = Alignment.Bottom) {
                Text("$percent", style = valueStyle, color = colors.text)
                Text("%", style = valueStyle.copy(fontSize = valueStyle.fontSize * 0.55f, fontWeight = FontWeight.Medium), color = colors.text2, modifier = Modifier.padding(bottom = 2.dp))
            }
        }
    }
}

/** The tick path of the check boxes (16×16 viewBox: M4 8.4 6.8 11.2 12 5). */
private fun tickPath(scale: Float, offset: Offset): Path = Path().apply {
    moveTo(offset.x + 4f * scale, offset.y + 8.4f * scale)
    lineTo(offset.x + 6.8f * scale, offset.y + 11.2f * scale)
    lineTo(offset.x + 12f * scale, offset.y + 5f * scale)
}

/** Draws the tick progressively (0..1), like the web app's stroke-dashoffset animation. */
private fun androidx.compose.ui.graphics.drawscope.DrawScope.drawTick(progress: Float, color: Color, boxSize: Float) {
    if (progress <= 0f) return
    val iconSize = boxSize * 0.64f
    val scale = iconSize / 16f
    val offset = Offset((boxSize - iconSize) / 2, (boxSize - iconSize) / 2)
    val full = tickPath(scale, offset)
    val measure = PathMeasure().apply { setPath(full, false) }
    val partial = Path()
    measure.getSegment(0f, measure.length * progress, partial, true)
    drawPath(partial, color, style = Stroke(2.2f * scale, cap = StrokeCap.Round, join = StrokeJoin.Round))
}

/** Habit row check box: rounded square, the habit's own colour when done. */
@Composable
fun HabitCheck(done: Boolean, fillDone: Color, tickColor: Color, modifier: Modifier = Modifier, size: Dp = 34.dp, future: Boolean = false) {
    val colors = Mink.colors
    val progress by animateFloatAsState(if (done) 1f else 0f, tween(200, delayMillis = if (done) 30 else 0, easing = FastOutSlowInEasing), label = "tick")
    val bg by animateColorAsState(if (done) fillDone else if (future) Color.Transparent else colors.fill, tween(180), label = "check")
    Box(
        modifier
            .size(size)
            .clip(RoundedCornerShape(10.dp))
            .background(bg)
            .then(if (future) Modifier.border(1.dp, colors.border, RoundedCornerShape(10.dp)) else Modifier)
            .drawBehind { drawTick(progress, tickColor, this.size.width) },
    )
}

/** Task check: a ring that fills green when done. */
@Composable
fun TaskCheck(done: Boolean, modifier: Modifier = Modifier, size: Dp = 26.dp) {
    val colors = Mink.colors
    val progress by animateFloatAsState(if (done) 1f else 0f, tween(200, easing = FastOutSlowInEasing), label = "tick")
    val bg by animateColorAsState(if (done) colors.accent else Color.Transparent, tween(180), label = "taskcheck")
    Box(
        modifier
            .size(size)
            .clip(CircleShape)
            .background(bg)
            .drawBehind {
                if (progress < 1f) drawCircle(colors.borderStrong.copy(alpha = colors.borderStrong.alpha * (1 - progress)), radius = this.size.minDimension / 2 - 0.875.dp.toPx(), style = Stroke(1.75.dp.toPx()))
                drawTick(progress, colors.onAccent, this.size.width)
            },
    )
}

/** A habit's chip: its emoji if it has one, otherwise its icon, on its soft tint. */
@Composable
fun HabitIcon(habit: Habit, size: Dp = 44.dp, modifier: Modifier = Modifier) {
    HabitIcon(habit.icon, habit.emoji, habit.color, size, modifier)
}

@Composable
fun HabitIcon(icon: String, emoji: String?, color: String, size: Dp = 44.dp, modifier: Modifier = Modifier) {
    val colors = Mink.colors
    val palette = HabitOptions.palette(color)
    val soft = Color(if (colors.dark) palette.darkSoft else palette.soft)
    val ink = Color(if (colors.dark) palette.darkInk else palette.ink)
    val radius = when {
        size >= 44.dp -> 12.dp
        size >= 32.dp -> 9.dp
        else -> 8.dp
    }
    Box(modifier.size(size).clip(RoundedCornerShape(radius)).background(soft), contentAlignment = Alignment.Center) {
        if (emoji != null) {
            Text(emoji, fontSize = with(LocalDensity.current) { (size.toPx() * 0.52f).toSp() })
        } else {
            MinkIcon(HabitOptions.iconRes(icon), ink, size = if (size >= 44.dp) 20.dp else 16.dp)
        }
    }
}

/** Small round icon used before settings rows (settings-row-icon). */
@Composable
fun RowIcon(@DrawableRes icon: Int, tint: Color, background: Color, modifier: Modifier = Modifier) {
    Box(modifier.size(32.dp).clip(RoundedCornerShape(9.dp)).background(background), contentAlignment = Alignment.Center) {
        MinkIcon(icon, tint, 17.dp)
    }
}

/** A quiet status pill (offline, sync problems). */
@Composable
fun Banner(text: String, warning: Boolean = false, modifier: Modifier = Modifier) {
    val colors = Mink.colors
    Row(
        modifier
            .widthIn(max = 640.dp)
            .fillMaxWidth()
            .clip(CircleShape)
            .background(if (warning) colors.warningBg else colors.fill)
            .padding(horizontal = 12.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MinkIcon(if (warning) R.drawable.ic_triangle_alert else R.drawable.ic_cloud_off, if (warning) colors.warningText else colors.text2, 14.dp)
        Text(text, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = if (warning) colors.warningText else colors.text2, maxLines = 2)
    }
}

/** A dashed-outline full-width action ("Add habit" in Edit mode). */
@Composable
fun DashedAction(text: String, @DrawableRes icon: Int, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val colors = Mink.colors
    Row(
        modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .clip(CircleShape)
            .drawBehind {
                val stroke = 1.dp.toPx()
                drawRoundRect(
                    colors.borderStrong,
                    topLeft = Offset(stroke / 2, stroke / 2),
                    size = Size(this.size.width - stroke, this.size.height - stroke),
                    cornerRadius = CornerRadius(this.size.height / 2),
                    style = Stroke(stroke, pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx()))),
                )
            }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = ripple(color = colors.accent), onClick = onClick),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MinkIcon(icon, colors.accentText, 18.dp)
        Text("  $text", style = MinkType.button, color = colors.accentText)
    }
}

/** A thin horizontal progress bar (list cards, widgets, insights). */
@Composable
fun ProgressBar(value: Float, modifier: Modifier = Modifier, height: Dp = 4.dp, track: Color = Mink.colors.fillStrong, fill: Color = Mink.colors.accent) {
    val animated by animateFloatAsState(value.coerceIn(0f, 1f), tween(250, easing = FastOutSlowInEasing), label = "bar")
    Box(
        modifier
            .fillMaxWidth()
            .height(height)
            .clip(CircleShape)
            .background(track)
            .drawBehind {
                if (animated > 0f) drawRoundRect(fill, size = Size(this.size.width * animated, this.size.height), cornerRadius = CornerRadius(this.size.height / 2))
            },
    )
}

val ZeroPadding = PaddingValues(0.dp)

@Composable
fun EmptyState(
    @DrawableRes icon: Int,
    title: String,
    message: String? = null,
    modifier: Modifier = Modifier,
    action: (@Composable () -> Unit)? = null,
) {
    val colors = Mink.colors
    Column(modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 40.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(48.dp).clip(RoundedCornerShape(14.dp)).background(colors.accentSoft), contentAlignment = Alignment.Center) {
            MinkIcon(icon, colors.accent, 22.dp)
        }
        Text(title, style = MinkType.sheetTitle, color = colors.text, modifier = Modifier.padding(top = 16.dp), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        if (message != null) {
            Text(message, style = MinkType.bodySmall, color = colors.text2, modifier = Modifier.padding(top = 4.dp).widthIn(max = 340.dp), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        }
        if (action != null) Box(Modifier.padding(top = 24.dp)) { action() }
    }
}

/** A one-line note card ("Nothing due today…"). */
@Composable
fun NoteCard(@DrawableRes icon: Int, text: String, modifier: Modifier = Modifier) {
    val colors = Mink.colors
    MinkCard(modifier.fillMaxWidth()) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            MinkIcon(icon, colors.accent, 18.dp)
            Text(text, style = MinkType.bodySmall, color = colors.text2, modifier = Modifier.padding(start = 8.dp))
        }
    }
}
