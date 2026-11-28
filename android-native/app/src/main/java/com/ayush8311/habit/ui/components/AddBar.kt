package com.ayush8311.habit.ui.components

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.ui.theme.Mink
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sign

enum class AddKind { HABIT, TASK }

/**
 * The Add slider (AddActionBar.jsx). In the Android app it adds tasks only
 * (`single` = TASK): tap, or slide the knob towards the task side. Settings → Tasks →
 * "Add bar slide" picks the side (`tasksFirst`). The two-kind mode (tap: a chooser,
 * slide towards a side: that kind) remains for callers that pass `single = null`.
 * With one kind the bar widens and splits: the green "Add new" knob takes 55% of it
 * at one end and the slide area for that kind the other 45%; tapping anywhere adds
 * that kind directly. The change animates both ways and depends only on state, so a
 * rotation or page change can never leave it stale.
 */
@Composable
fun AddActionBar(
    tasksFirst: Boolean,
    single: AddKind?,
    onTap: () -> Unit,
    onAdd: (AddKind) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Mink.colors
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val leftKind = if (tasksFirst) AddKind.TASK else AddKind.HABIT
    val rightKind = if (leftKind == AddKind.TASK) AddKind.HABIT else AddKind.TASK
    // In single mode the kind's area sits on its usual side; the knob rests at the other end.
    val singleSide = single?.let { if (it == leftKind) -1f else 1f } ?: 1f
    val mode by animateFloatAsState(if (single != null) 1f else 0f, tween(280, easing = FastOutSlowInEasing), label = "mode")
    val gutter by animateDpAsState(if (single != null) 8.dp else 16.dp, tween(280), label = "gutter")
    val maxWidth by animateDpAsState(if (single != null) 640.dp else 560.dp, tween(280), label = "max")
    val currentSingle by rememberUpdatedState(single)
    var dx by remember { mutableFloatStateOf(0f) }
    var lockedUntil by remember { mutableLongStateOf(0L) }
    var knobWidth by remember { mutableIntStateOf(0) }
    val label = "Add new"
    val spokenLabel = when (single) {
        AddKind.TASK -> "Add new task"
        AddKind.HABIT -> "Add new habit"
        null -> "Add new"
    }

    BoxWithConstraints(modifier.fillMaxWidth().padding(horizontal = gutter), contentAlignment = Alignment.Center) {
        val barWidth = minOf(this.maxWidth, maxWidth)
        val barPx = with(density) { barWidth.toPx() }
        // One kind: the knob and the kind's area split the inside of the bar 55 / 45.
        val inner = barWidth - 12.dp
        val knobSingle = inner * 0.55f
        val areaWidth = inner * 0.45f - 4.dp
        val inset = with(density) { 6.dp.toPx() }
        val knobPx = knobWidth.toFloat()
        val centerRest = (barPx - knobPx) / 2
        val sideRest = if (singleSide > 0) inset else barPx - knobPx - inset
        val rest = centerRest + (sideRest - centerRest) * mode
        // How far the knob may travel towards each side from where it rests.
        val travelRight = barPx - knobPx - inset - rest
        val travelLeft = rest - inset
        fun commitDistance(travel: Float) = max(with(density) { 56.dp.toPx() }, travel * 0.45f)
        fun visual(raw: Float): Float {
            val allowed = currentSingle == null || sign(raw) == singleSide
            val travel = if (raw > 0) travelRight else travelLeft
            if (!allowed) return sign(raw) * minOf(abs(raw) * 0.2f, with(density) { 20.dp.toPx() })
            val over = abs(raw) - travel
            return if (over > 0) sign(raw) * (travel + over * 0.25f) else raw
        }
        fun finish() {
            val raw = dx
            val target = when {
                raw >= commitDistance(travelRight) && (currentSingle == null || singleSide > 0) -> if (currentSingle != null) currentSingle else rightKind
                raw <= -commitDistance(travelLeft) && (currentSingle == null || singleSide < 0) -> if (currentSingle != null) currentSingle else leftKind
                else -> null
            }
            if (target == null) {
                scope.launch { animate(dx, 0f, animationSpec = tween(220)) { v, _ -> dx = v } }
                return
            }
            lockedUntil = System.currentTimeMillis() + 700
            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
            val end = if (raw > 0) travelRight else -travelLeft
            scope.launch {
                animate(dx, end, animationSpec = tween(170)) { v, _ -> dx = v }
                onAdd(target)
                dx = 0f
            }
        }
        val drag = rememberDraggableState { delta -> dx += delta }
        val offset = visual(dx)
        val swipe = (offset / maxOf(if (offset > 0) travelRight else travelLeft, 1f)).coerceIn(-1f, 1f)

        Box(
            Modifier
                .width(barWidth)
                .height(62.dp)
                .shadow(10.dp, CircleShape, ambientColor = colors.shadow.copy(alpha = 0.12f), spotColor = colors.shadow.copy(alpha = 0.22f))
                .clip(CircleShape)
                .background(colors.surface)
                .border(1.dp, colors.borderStrong, CircleShape)
                // The knob can rest near a screen edge: a slide that starts there is the
                // bar's, not Android's Back gesture.
                .systemGestureExclusion()
                .draggable(drag, Orientation.Horizontal, onDragStopped = { finish() })
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {
                    if (System.currentTimeMillis() < lockedUntil) return@clickable
                    lockedUntil = System.currentTimeMillis() + 700
                    haptics.performHapticFeedback(HapticFeedbackType.ContextClick)
                    val kind = currentSingle
                    if (kind != null) onAdd(kind) else onTap()
                }
                .semantics {
                    contentDescription = if (single != null) spokenLabel else "Add new. Opens a choice of habit or task. Swipe right for a new ${rightKind.name.lowercase()}, or left for a new ${leftKind.name.lowercase()}."
                    customActions = if (single != null) emptyList() else listOf(
                        CustomAccessibilityAction("New habit") { onAdd(AddKind.HABIT); true },
                        CustomAccessibilityAction("New task") { onAdd(AddKind.TASK); true },
                    )
                },
        ) {
            // The single kind's wide area (about half the bar), fading in.
            if (mode > 0f && single != null) {
                Box(
                    Modifier
                        .align(if (singleSide > 0) Alignment.CenterEnd else Alignment.CenterStart)
                        .padding(6.dp)
                        .fillMaxHeight()
                        .width(areaWidth * mode)
                        .alpha(mode)
                        .clip(CircleShape)
                        .background(colors.accentSoft),
                )
            }
            Hints(leftKind, rightKind, single, singleSide, mode, areaWidth, colors.text2, colors.accentText)
            // The knob, with a white copy of the hints clipped to it, so wherever it
            // covers a label the label shows in white on green.
            Box(
                Modifier
                    .align(Alignment.CenterStart)
                    .offset { androidx.compose.ui.unit.IntOffset((rest + offset).roundToInt(), 0) }
                    .height(50.dp)
                    .then(if (single != null) Modifier.width(lerp(0.dp, knobSingle, mode).coerceAtLeast(120.dp)) else Modifier)
                    .onSizeChanged { knobWidth = it.width }
                    .shadow(4.dp, CircleShape, ambientColor = colors.accent, spotColor = colors.accent)
                    .clip(CircleShape)
                    .background(if (dx != 0f) colors.accentPressed else colors.accent),
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    Modifier.layout { measurable, _ ->
                        val placeable = measurable.measure(Constraints.fixed(barPx.roundToInt(), with(density) { 62.dp.roundToPx() }))
                        layout(0, 0) {
                            // This 0×0 box sits at the knob's centre; the copy starts where the bar starts.
                            placeable.place(-(rest + offset).roundToInt() - knobWidth / 2, -with(density) { 6.dp.roundToPx() } - with(density) { 25.dp.roundToPx() })
                        }
                    },
                ) {
                    Hints(leftKind, rightKind, single, singleSide, mode, areaWidth, colors.onAccent, colors.onAccent)
                }
                Row(
                    Modifier.padding(horizontal = 16.dp).graphicsLayer { alpha = (1f - abs(swipe) * 1.6f).coerceIn(0f, 1f) },
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    MinkIcon(R.drawable.ic_plus, colors.onAccent, 19.dp)
                    // Steps down rather than clipping at large font sizes.
                    BasicText(
                        " $label",
                        modifier = Modifier.weight(1f, fill = false),
                        style = TextStyle(fontWeight = FontWeight.SemiBold, color = colors.onAccent),
                        maxLines = 1,
                        softWrap = false,
                        autoSize = TextAutoSize.StepBased(minFontSize = 11.sp, maxFontSize = 16.sp, stepSize = 0.5.sp),
                    )
                }
            }
        }
    }
}

@Composable
private fun Hints(left: AddKind, right: AddKind, single: AddKind?, singleSide: Float, mode: Float, areaWidth: Dp, color: Color, singleColor: Color) {
    Box(Modifier.fillMaxWidth().height(62.dp).padding(horizontal = 6.dp)) {
        // Normal: "‹ Habit" on the left, "Task ›" on the right (order from Settings).
        val leftAlpha = if (single == null || singleSide < 0) 1f else 1f - mode
        val rightAlpha = if (single == null || singleSide > 0) 1f else 1f - mode
        Row(
            Modifier
                .align(Alignment.CenterStart)
                .then(if (single != null && singleSide < 0) Modifier.width(areaWidth) else Modifier)
                .padding(horizontal = 16.dp)
                .alpha(leftAlpha),
            horizontalArrangement = if (single != null && singleSide < 0) Arrangement.Center else Arrangement.Start,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MinkIcon(R.drawable.ic_chevron_left, if (single != null && singleSide < 0) singleColor else color, 17.dp)
            Text(if (left == AddKind.HABIT) "Habit" else "Task", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (single != null && singleSide < 0) singleColor else color)
        }
        Row(
            Modifier
                .align(if (single != null && singleSide > 0) Alignment.CenterEnd else Alignment.CenterEnd)
                .then(if (single != null && singleSide > 0) Modifier.width(areaWidth) else Modifier)
                .padding(horizontal = 16.dp)
                .alpha(rightAlpha),
            horizontalArrangement = if (single != null && singleSide > 0) Arrangement.Center else Arrangement.End,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(if (right == AddKind.HABIT) "Habit" else "Task", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (single != null && singleSide > 0) singleColor else color)
            MinkIcon(R.drawable.ic_chevron_right, if (single != null && singleSide > 0) singleColor else color, 17.dp)
        }
    }
}
