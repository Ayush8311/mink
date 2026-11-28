package com.ayush8311.habit.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListItemInfo
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.zIndex
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.sign

// ── Swipe rows ──────────────────────────────────────────────────────────────

data class SwipeAction(val label: String, @DrawableRes val icon: Int, val color: Color, val onCommit: () -> Unit)

/**
 * A list row with the web app's gestures (useSwipeRow + swipe.js): tap, long
 * press, and sideways swipes that act once the row has travelled 30% of its width
 * (kept between 72 and 140 dp). A side without an action only gives a little.
 * Vertical movement stays with the list, so scrolling never triggers a swipe. The
 * row follows the finger in the draw phase only (no recomposition per frame).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SwipeRow(
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    right: SwipeAction? = null,
    left: SwipeAction? = null,
    background: Color = Mink.colors.surface,
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null,
    clickLabel: String? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val colors = Mink.colors
    val haptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()
    var width by remember { mutableFloatStateOf(1f) }
    var raw by remember { mutableFloatStateOf(0f) }
    var armed by remember { mutableStateOf(false) }
    val currentRight by rememberUpdatedState(right)
    val currentLeft by rememberUpdatedState(left)
    val minCommit = with(density) { 72.dp.toPx() }
    val maxCommit = with(density) { 140.dp.toPx() }
    fun commitDistance() = (width * 0.3f).coerceIn(minCommit, maxCommit)
    fun visual(dx: Float): Float {
        val allowed = if (dx > 0) currentRight != null else currentLeft != null
        if (!allowed) return sign(dx) * min(abs(dx) * 0.2f, with(density) { 24.dp.toPx() })
        val d = commitDistance()
        val over = abs(dx) - d
        return if (over > 0) sign(dx) * (d + over * 0.35f) else dx
    }
    var settle: Job? by remember { mutableStateOf(null) }
    val drag = rememberDraggableState { delta ->
        raw += delta
        val nowArmed = abs(raw) >= commitDistance() && (if (raw > 0) currentRight != null else currentLeft != null)
        if (nowArmed && !armed) haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
        armed = nowArmed
    }
    val actions = buildList {
        right?.let { add(CustomAccessibilityAction(it.label) { it.onCommit(); true }) }
        left?.let { add(CustomAccessibilityAction(it.label) { it.onCommit(); true }) }
        onLongClick?.let { add(CustomAccessibilityAction("Edit") { it(); true }) }
    }

    Box(
        modifier
            .onSizeChanged { width = it.width.toFloat().coerceAtLeast(1f) }
            .semantics { customActions = actions },
    ) {
        // The action revealed behind the row on the side it moves away from.
        if (raw != 0f) {
            val action = if (raw > 0) right else left
            if (action != null) {
                val progress = (abs(raw) / commitDistance()).coerceIn(0f, 1f)
                val bg = if (armed) action.color else action.color.copy(alpha = 0.16f).compositeOver(colors.surface)
                val fg = if (armed) colors.onAccent else action.color
                Row(
                    Modifier.matchParentSize().background(bg).padding(horizontal = 24.dp),
                    horizontalArrangement = if (raw > 0) Arrangement.Start else Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    val alpha = 0.4f + progress * 0.6f
                    if (raw > 0) MinkIcon(action.icon, fg.copy(alpha = alpha), 18.dp, Modifier.graphicsLayer { scaleX = if (armed) 1.15f else 1f; scaleY = scaleX })
                    Text(" ${action.label} ", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = fg.copy(alpha = alpha))
                    if (raw < 0) MinkIcon(action.icon, fg.copy(alpha = alpha), 18.dp, Modifier.graphicsLayer { scaleX = if (armed) 1.15f else 1f; scaleY = scaleX })
                }
            }
        }
        Box(
            Modifier
                .fillMaxWidth()
                .graphicsLayer { translationX = visual(raw) }
                .background(background)
                .draggable(
                    state = drag,
                    orientation = Orientation.Horizontal,
                    enabled = enabled && (right != null || left != null),
                    onDragStarted = { settle?.cancel() },
                    onDragStopped = {
                        val dx = raw
                        val d = commitDistance()
                        val action = when {
                            dx >= d -> currentRight
                            dx <= -d -> currentLeft
                            else -> null
                        }
                        armed = false
                        settle = scope.launch {
                            animate(raw, 0f, animationSpec = tween(220)) { value, _ -> raw = value }
                        }
                        if (action != null) {
                            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                            action.onCommit()
                        }
                    },
                )
                .combinedClickable(
                    enabled = enabled,
                    onClickLabel = clickLabel,
                    onLongClick = onLongClick?.let { long -> { haptics.performHapticFeedback(HapticFeedbackType.LongPress); long() } },
                    onClick = onClick,
                ),
            content = content,
        )
    }
}

private fun Color.compositeOver(background: Color): Color {
    val a = alpha
    return Color(
        red = red * a + background.red * (1 - a),
        green = green * a + background.green * (1 - a),
        blue = blue * a + background.blue * (1 - a),
        alpha = 1f,
    )
}

// ── Drag to reorder ─────────────────────────────────────────────────────────

/**
 * One group of reorderable rows (e.g. the habits, or the pending tasks of one
 * list) with its working order while dragging. Keys are "<prefix><id>", unique on
 * the page; [commit] saves the new order once, when the drag ends.
 */
@Stable
class ReorderList(ids: List<String>, val prefix: String, private val commit: (List<String>) -> Unit) {
    var order by mutableStateOf(ids)
        private set
    val keys: Set<String> get() = order.mapTo(HashSet()) { prefix + it }

    fun owns(key: Any) = key is String && key.startsWith(prefix) && key.removePrefix(prefix) in order

    fun move(from: Any, to: Any) {
        val list = order.toMutableList()
        val a = list.indexOf((from as String).removePrefix(prefix))
        val b = list.indexOf((to as String).removePrefix(prefix))
        if (a < 0 || b < 0) return
        list.add(b, list.removeAt(a))
        order = list
    }

    fun drop() = commit(order)
}

@Composable
fun rememberReorderList(ids: List<String>, prefix: String, commit: (List<String>) -> Unit): ReorderList {
    val save by rememberUpdatedState(commit)
    return remember(ids, prefix) { ReorderList(ids, prefix) { save(it) } }
}

/**
 * Drag-and-drop reordering inside a LazyColumn (Edit mode). Items keep their lazy
 * keys; a drag moves within its own [ReorderList] only, so it never leaves its
 * group, and the group's order is saved once on drop.
 */
@Stable
class ReorderState(
    val listState: LazyListState,
    private val scope: CoroutineScope,
    private val groups: () -> List<ReorderList>,
) {
    var draggingKey by mutableStateOf<Any?>(null)
        private set
    var offset by mutableFloatStateOf(0f)
        private set
    private var autoScroll: Job? = null

    private fun info(key: Any): LazyListItemInfo? = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.key == key }
    private fun group(key: Any) = groups().firstOrNull { it.owns(key) }

    fun start(key: Any) {
        draggingKey = key
        offset = 0f
    }

    fun drag(dy: Float) {
        val key = draggingKey ?: return
        val group = group(key) ?: return
        offset += dy
        val current = info(key) ?: return
        val center = current.offset + offset + current.size / 2
        val target = listState.layoutInfo.visibleItemsInfo.firstOrNull {
            it.key != key && center > it.offset && center < it.offset + it.size && group.owns(it.key)
        }
        if (target != null) {
            group.move(key, target.key)
            // The item now sits where the target was: keep it under the finger.
            offset += current.offset - target.offset
        }
        startAutoScroll()
    }

    private fun startAutoScroll() {
        if (autoScroll?.isActive == true) return
        autoScroll = scope.launch {
            while (isActive && draggingKey != null) {
                val key = draggingKey ?: break
                val current = info(key) ?: break
                val viewportEnd = listState.layoutInfo.viewportEndOffset - listState.layoutInfo.afterContentPadding
                val viewportStart = listState.layoutInfo.viewportStartOffset + listState.layoutInfo.beforeContentPadding
                val top = current.offset + offset
                val bottom = top + current.size
                val edge = 120f
                val speed = when {
                    bottom > viewportEnd - edge -> ((bottom - (viewportEnd - edge)) / edge).coerceIn(0f, 1f) * 18f
                    top < viewportStart + edge -> -((viewportStart + edge - top) / edge).coerceIn(0f, 1f) * 18f
                    else -> 0f
                }
                if (speed == 0f) break
                val consumed = listState.scrollBy(speed)
                offset += consumed
                drag(0f)
                delay(16)
            }
        }
    }

    fun end() {
        val key = draggingKey
        draggingKey = null
        offset = 0f
        autoScroll?.cancel()
        if (key != null) group(key)?.drop()
    }
}

@Composable
fun rememberReorderState(listState: LazyListState, vararg groups: ReorderList): ReorderState {
    val scope = rememberCoroutineScope()
    val current by rememberUpdatedState(groups.toList())
    return remember(listState) { ReorderState(listState, scope) { current } }
}

/** Applied to a reorderable item: lifts and follows the finger while dragged. */
fun Modifier.reorderable(state: ReorderState, key: Any): Modifier {
    val dragging = state.draggingKey == key
    return this
        .zIndex(if (dragging) 1f else 0f)
        .graphicsLayer {
            if (state.draggingKey == key) {
                translationY = state.offset
                shadowElevation = 12.dp.toPx()
                shape = RoundedCornerShape(14.dp)
                clip = false
            }
        }
}

/** The grip handle that starts a drag (Edit mode). */
@Composable
fun ReorderHandle(state: ReorderState, key: Any, label: String, modifier: Modifier = Modifier) {
    val colors = Mink.colors
    val haptics = LocalHapticFeedback.current
    val dragging = state.draggingKey == key
    Box(
        modifier
            .size(48.dp)
            .pointerInput(key) {
                detectVerticalDragGestures(
                    onDragStart = { haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate); state.start(key) },
                    onVerticalDrag = { change, amount -> change.consume(); state.drag(amount) },
                    onDragEnd = { state.end() },
                    onDragCancel = { state.end() },
                )
            }
            .semantics { this.customActions = emptyList() },
        contentAlignment = Alignment.Center,
    ) {
        MinkIcon(com.ayush8311.habit.R.drawable.ic_grip_vertical, if (dragging) colors.accent else colors.text3, 20.dp, description = "Reorder $label")
    }
}

/** Long-press anywhere on a card to drag it (task list cards in Edit mode). */
fun Modifier.longPressDrag(state: ReorderState, key: Any, onStart: () -> Unit = {}): Modifier = pointerInput(key) {
    detectDragGesturesAfterLongPress(
        onDragStart = { onStart(); state.start(key) },
        onDrag = { change, amount -> change.consume(); state.drag(amount.y) },
        onDragEnd = { state.end() },
        onDragCancel = { state.end() },
    )
}

// ── Wheel pickers ───────────────────────────────────────────────────────────

/** One column of a wheel picker (WheelPicker.jsx): snaps to the centred value. */
@Composable
fun WheelColumn(
    options: List<String>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    itemHeight: Dp = 38.dp,
    visible: Int = 5,
) {
    val colors = Mink.colors
    val state = rememberLazyListState(initialFirstVisibleItemIndex = selectedIndex.coerceIn(0, (options.size - 1).coerceAtLeast(0)))
    val fling = rememberSnapFlingBehavior(state)
    val itemPx = with(LocalDensity.current) { itemHeight.toPx() }
    val select by rememberUpdatedState(onSelect)
    val haptics = LocalHapticFeedback.current

    fun centred(): Int {
        val first = state.firstVisibleItemIndex
        val extra = if (state.firstVisibleItemScrollOffset > itemPx / 2) 1 else 0
        return (first + extra).coerceIn(0, options.lastIndex)
    }

    LaunchedEffect(state) {
        snapshotFlow { state.isScrollInProgress }.distinctUntilChanged().collect { scrolling ->
            if (!scrolling) {
                val index = centred()
                if (index != selectedIndex) select(index)
            }
        }
    }
    LaunchedEffect(state) {
        snapshotFlow { centred() }.distinctUntilChanged().collect { if (state.isScrollInProgress) haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick) }
    }
    // External changes (e.g. Feb has fewer days) move the wheel.
    LaunchedEffect(selectedIndex, options.size) {
        if (!state.isScrollInProgress && centred() != selectedIndex) state.scrollToItem(selectedIndex.coerceIn(0, options.lastIndex))
    }

    Box(modifier.height(itemHeight * visible).semantics {
        customActions = listOf(
            CustomAccessibilityAction("Next $label") { if (selectedIndex < options.lastIndex) select(selectedIndex + 1); true },
            CustomAccessibilityAction("Previous $label") { if (selectedIndex > 0) select(selectedIndex - 1); true },
        )
    }) {
        LazyColumn(
            state = state,
            flingBehavior = fling,
            contentPadding = PaddingValues(vertical = itemHeight * (visible / 2)),
            modifier = Modifier.fillMaxSize(),
        ) {
            itemsIndexed(options) { index, option ->
                val selected = index == selectedIndex
                Box(Modifier.fillMaxWidth().height(itemHeight), contentAlignment = Alignment.Center) {
                    Text(
                        option,
                        fontSize = if (selected) 20.sp else 18.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (selected) colors.text else colors.text3,
                        textAlign = TextAlign.Center,
                    )
                }
            }
        }
    }
}

/** Several wheel columns over one shared highlight band. */
@Composable
fun WheelGroup(modifier: Modifier = Modifier, itemHeight: Dp = 38.dp, content: @Composable () -> Unit) {
    val colors = Mink.colors
    Box(modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Box(Modifier.fillMaxWidth().height(itemHeight).clip(RoundedCornerShape(10.dp)).background(colors.fill))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) { content() }
    }
}

// ── Sheets and dialogs ──────────────────────────────────────────────────────

/**
 * A bottom sheet in MINK's style. `content` receives `close`, which animates it out first.
 *
 * Insets are handled here, once: the sheet never goes above the status bar (or a
 * camera cutout), and its content is padded for the navigation bar and the
 * keyboard. Material's own content insets are switched off, as they padded the
 * top a second time (a status bar's height of empty space above the handle) while
 * the sheet itself still slid under the status bar.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MinkSheet(
    onDismiss: () -> Unit,
    fullHeight: Boolean = false,
    content: @Composable (close: () -> Unit) -> Unit,
) {
    val colors = Mink.colors
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    val close: () -> Unit = {
        scope.launch { state.hide() }.invokeOnCompletion { if (!state.isVisible) onDismiss() }
    }
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = state,
        containerColor = colors.surface,
        contentColor = colors.text,
        scrimColor = colors.backdrop,
        shape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp),
        dragHandle = { BottomSheetDefaults.DragHandle(color = colors.fillStrong, width = 36.dp, height = 4.dp) },
        contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
        modifier = Modifier
            .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top))
            .padding(top = if (fullHeight) 8.dp else 0.dp),
    ) {
        Column(Modifier.fillMaxWidth().widthIn(max = 640.dp).align(Alignment.CenterHorizontally).navigationBarsPadding().imePadding()) {
            content(close)
        }
    }
}

@Composable
fun ConfirmDialog(
    title: String,
    message: String,
    confirmLabel: String,
    danger: Boolean,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = Mink.colors
    Dialog(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .widthIn(max = 380.dp)
                .fillMaxWidth()
                .minkCard(colors)
                .padding(24.dp),
        ) {
            Text(title, style = MinkType.sheetTitle, color = colors.text)
            Spacer(Modifier.height(8.dp))
            Text(message, style = MinkType.bodySmall, color = colors.text2)
            Spacer(Modifier.height(20.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                PillButton("Cancel", onDismiss, variant = ButtonVariant.GHOST)
                Spacer(Modifier.width(8.dp))
                PillButton(confirmLabel, onConfirm, variant = if (danger) ButtonVariant.DANGER else ButtonVariant.PRIMARY)
            }
        }
    }
}

