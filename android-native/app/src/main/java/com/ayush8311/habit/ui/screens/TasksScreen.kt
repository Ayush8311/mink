package com.ayush8311.habit.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.domain.Priority
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.domain.TaskRules
import com.ayush8311.habit.ui.components.ButtonVariant
import com.ayush8311.habit.ui.components.CircleIconButton
import com.ayush8311.habit.ui.components.EmptyState
import com.ayush8311.habit.ui.components.GroupPosition
import com.ayush8311.habit.ui.components.IconButtonVariant
import com.ayush8311.habit.ui.components.MinkCard
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.NoteCard
import com.ayush8311.habit.ui.components.PillButton
import com.ayush8311.habit.ui.components.ProgressBar
import com.ayush8311.habit.ui.components.ReorderHandle
import com.ayush8311.habit.ui.components.ReorderList
import com.ayush8311.habit.ui.components.ReorderState
import com.ayush8311.habit.ui.components.ScreenHeader
import com.ayush8311.habit.ui.components.SectionTitle
import com.ayush8311.habit.ui.components.SwipeAction
import com.ayush8311.habit.ui.components.SwipeRow
import com.ayush8311.habit.ui.components.TaskCheck
import com.ayush8311.habit.ui.components.groupedCard
import com.ayush8311.habit.ui.components.minkCard
import com.ayush8311.habit.ui.components.rememberReorderList
import com.ayush8311.habit.ui.components.rememberReorderState
import com.ayush8311.habit.ui.components.reorderable
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkColors
import com.ayush8311.habit.ui.theme.MinkType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Immutable
data class TaskActions(
    val toggle: (id: String, done: Boolean) -> Unit,
    val edit: (id: String) -> Unit,
    val postpone: (id: String) -> Unit,
    val delete: (id: String) -> Unit,
    val reorder: (List<String>) -> Unit,
    val reorderLists: (List<String>) -> Unit,
    val openList: (String?) -> Unit,
    val newList: () -> Unit,
    val editList: (String) -> Unit,
    val addTask: (listId: String?) -> Unit,
    val clearCompleted: (Set<String>) -> Unit,
)

/**
 * Tasks just ticked off in a list, kept in their place for a moment so the tick and
 * the strike-through can be seen, then let go so the row animates out and the rest
 * move up. Only how the list looks: the completion is saved at once, so progress
 * and every other view are right straight away. Ticking a lingering task again
 * (undo) keeps it where it is.
 */
@Stable
class LingeringTasks internal constructor(private val scope: CoroutineScope) {
    private val tokens = mutableStateMapOf<String, Long>()
    private var next = 0L

    operator fun contains(id: String): Boolean = id in tokens

    fun start(id: String) {
        val token = ++next
        tokens[id] = token
        scope.launch {
            delay(LINGER_MS)
            // Only the latest tick of this task lets it go.
            if (tokens[id] == token) tokens.remove(id)
        }
    }

    fun cancel(id: String) {
        tokens.remove(id)
    }

    /** [actions] with completions going through here first. */
    fun wrap(actions: TaskActions): TaskActions = actions.copy(
        toggle = { id, done ->
            if (done) start(id) else cancel(id)
            actions.toggle(id, done)
        },
    )

    /** Pending tasks of a view, plus the ones just ticked off there (in their places). */
    fun pending(tasks: List<TaskItem>): List<TaskItem> = tasks.filter { !it.isDone || it.id in this }

    fun completed(tasks: List<TaskItem>): List<TaskItem> = tasks.filter { it.isDone && it.id !in this }

    companion object {
        /** Tick (200ms) and strike-through (320ms), then a short look before it goes. */
        const val LINGER_MS = 900L
    }
}

@Composable
fun rememberLingeringTasks(): LingeringTasks {
    val scope = rememberCoroutineScope()
    return remember(scope) { LingeringTasks(scope) }
}

/**
 * The Tasks page: the Inbox (Today, then General Tasks), the user's lists, and the
 * completed tasks collapsed at the very bottom. Opening a list shows only that
 * list. Today and General are views of the same stored tasks, so a change made
 * anywhere shows everywhere. No count decorations, by design.
 */
@Composable
fun TasksScreen(
    tasks: List<TaskItem>,
    lists: List<TaskList>,
    today: String,
    openListId: String?,
    homeState: LazyListState,
    contentPadding: PaddingValues,
    actions: TaskActions,
) {
    val current = openListId?.let { id -> lists.firstOrNull { it.id == id } }
    AnimatedContent(
        targetState = current,
        contentKey = { it?.id },
        transitionSpec = {
            if (targetState != null) {
                (fadeIn(tween(230, delayMillis = 60)) + scaleIn(tween(320, easing = FastOutSlowInEasing), initialScale = 0.96f)) togetherWith fadeOut(tween(110))
            } else {
                fadeIn(tween(200, delayMillis = 50)) togetherWith (fadeOut(tween(90)) + scaleOut(tween(280), targetScale = 0.97f))
            }
        },
        label = "list",
    ) { list ->
        if (list == null) {
            TasksHome(tasks, lists, today, homeState, contentPadding, actions)
        } else {
            BackHandler { actions.openList(null) }
            ListView(list, tasks, today, contentPadding, actions)
        }
    }
}

@Composable
private fun TasksHome(
    tasks: List<TaskItem>,
    lists: List<TaskList>,
    today: String,
    state: LazyListState,
    contentPadding: PaddingValues,
    actions: TaskActions,
) {
    val colors = Mink.colors
    var editing by rememberSaveable { mutableStateOf(false) }
    val lingering = rememberLingeringTasks()
    val rowActions = remember(actions, lingering) { lingering.wrap(actions) }
    val todays = remember(tasks, today) { TaskRules.todays(tasks, today) }
    val general = remember(tasks, today) { TaskRules.general(tasks, today) }
    val todayPending = lingering.pending(todays)
    val generalPending = lingering.pending(general)
    val completed = lingering.completed(todays + general).sortedBy { it.position }
    val canEdit = tasks.isNotEmpty() || lists.isNotEmpty()
    val isEditing = editing && canEdit
    val listNames = remember(lists) { lists.associate { it.id to it.name } }

    val todayOrder = rememberReorderList(todayPending.map { it.id }, "today:", actions.reorder)
    val generalOrder = rememberReorderList(generalPending.map { it.id }, "general:", actions.reorder)
    val listOrder = rememberReorderList(lists.map { it.id }, "list:", actions.reorderLists)
    val reorder = rememberReorderState(state, todayOrder, generalOrder, listOrder)
    var showCompleted by rememberSaveable { mutableStateOf(false) }

    LazyColumn(state = state, contentPadding = contentPadding, modifier = Modifier.fillMaxSize()) {
        item(key = "header") {
            ScreenHeader(
                title = "Tasks",
                eyebrow = Dates.formatFullDate(today),
                actions = if (canEdit) {
                    { PillButton(if (isEditing) "Done" else "Edit", { editing = !editing }, variant = ButtonVariant.TERTIARY) }
                } else {
                    null
                },
            )
        }
        item(key = "inbox-title") {
            Row(Modifier.padding(start = 4.dp, bottom = 4.dp, top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(30.dp).clip(RoundedCornerShape(9.dp)).background(colors.accentSoft), contentAlignment = Alignment.Center) {
                    MinkIcon(R.drawable.ic_inbox, colors.accentText, 18.dp)
                }
                Text("Inbox", fontSize = 20.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.02).em, color = colors.text, modifier = Modifier.padding(start = 8.dp).semantics { heading() })
            }
        }
        pendingSection(
            prefix = "today:", title = "Today", tasks = todayOrder.orderedFrom(todayPending), today = today, editing = isEditing,
            reorder = reorder, listNames = listNames, actions = rowActions,
            empty = {
                NoteCard(
                    R.drawable.ic_sun_medium,
                    if (todays.isEmpty()) "Nothing due today. Tasks from any list with today’s date show up here." else "All caught up for today.",
                )
            },
        )
        pendingSection(
            prefix = "general:", title = "General Tasks", tasks = generalOrder.orderedFrom(generalPending), today = today, editing = isEditing,
            reorder = reorder, listNames = null, actions = rowActions,
            empty = {
                NoteCard(R.drawable.ic_inbox, if (general.isEmpty()) "No general tasks. Tasks you add without a list go here." else "All caught up.")
            },
        )

        item(key = "lists-title") {
            Row(Modifier.fillMaxWidth().padding(top = 32.dp, bottom = 8.dp).heightIn(min = 32.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    (if (isEditing && lists.size > 1) "Other task lists · drag to reorder" else "Other task lists").uppercase(),
                    style = MinkType.sectionTitle, color = colors.text2,
                    modifier = Modifier.weight(1f).padding(start = 4.dp).semantics { heading() },
                )
                if (lists.isNotEmpty() && !isEditing) PillButton("New list", actions.newList, variant = ButtonVariant.TERTIARY, icon = R.drawable.ic_list_plus, small = true)
            }
        }
        if (lists.isEmpty()) {
            item(key = "lists-empty") {
                MinkCard(Modifier.fillMaxWidth()) {
                    EmptyState(
                        icon = R.drawable.ic_list_todo,
                        title = "No lists yet",
                        message = "Make a list for each part of life, like Errands, Work or Groceries.",
                        action = { PillButton("Create your first list", actions.newList, icon = R.drawable.ic_list_plus) },
                    )
                }
            }
        } else if (isEditing) {
            // Edit mode: whole lists as rows with drag handles; tapping can't open one.
            val ordered = listOrder.orderedFrom(lists)
            itemsIndexed(ordered, key = { _, list -> "list:${list.id}" }) { index, list ->
                Box(Modifier.reorderable(reorder, "list:${list.id}").groupedCard(GroupPosition.of(index, ordered.size), colors, separatorInset = 16.dp)) {
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 60.dp).clickable { actions.editList(list.id) }.padding(start = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(Modifier.size(32.dp).clip(RoundedCornerShape(9.dp)).background(colors.accentSoft), contentAlignment = Alignment.Center) {
                            MinkIcon(R.drawable.ic_list, colors.accentText, 17.dp)
                        }
                        Text(list.name, style = MinkType.rowTitle, color = colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(start = 12.dp))
                        ReorderHandle(reorder, "list:${list.id}", list.name, Modifier.padding(end = 4.dp))
                    }
                }
            }
        } else {
            item(key = "lists-grid") { ListGrid(lists, tasks, actions) }
        }

        completedSection("done:", completed, showCompleted, { showCompleted = !showCompleted }, today, listNames, rowActions)
    }
}

/** List cards in a responsive grid (148dp minimum, like the web's auto-fill grid). */
@Composable
private fun ListGrid(lists: List<TaskList>, tasks: List<TaskItem>, actions: TaskActions) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val columns = ((maxWidth.value + 12) / (148 + 12)).toInt().coerceAtLeast(2)
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            lists.chunked(columns).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    row.forEach { list ->
                        val listTasks = tasks.filter { it.listId == list.id }
                        val done = listTasks.count { it.isDone }
                        ListCard(list, if (listTasks.isEmpty()) 0f else done.toFloat() / listTasks.size, Modifier.weight(1f)) { actions.openList(list.id) }
                    }
                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

@Composable
private fun ListCard(list: TaskList, progress: Float, modifier: Modifier, onOpen: () -> Unit) {
    val colors = Mink.colors
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.98f else 1f, tween(150), label = "card")
    Column(
        modifier
            .scale(scale)
            .aspectRatio(6f / 5f)
            .minkCard(colors)
            .clickable(interaction, indication = null, onClickLabel = "Open list", onClick = onOpen)
            .padding(16.dp)
            .semantics { contentDescription = "${list.name}. Open list" },
    ) {
        Box(Modifier.size(36.dp).clip(RoundedCornerShape(11.dp)).background(colors.accentSoft), contentAlignment = Alignment.Center) {
            MinkIcon(R.drawable.ic_list, colors.accentText, 20.dp)
        }
        Spacer(Modifier.weight(1f))
        Text(list.name, style = MinkType.listCardName, color = colors.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.size(8.dp))
        ProgressBar(progress)
    }
}

/** One list's tasks, opened from its card. Back (and system Back) returns to Tasks. */
@Composable
private fun ListView(list: TaskList, tasks: List<TaskItem>, today: String, contentPadding: PaddingValues, actions: TaskActions) {
    val colors = Mink.colors
    val state = rememberLazyListState()
    var editing by rememberSaveable(list.id) { mutableStateOf(false) }
    var showCompleted by rememberSaveable(list.id) { mutableStateOf(false) }
    val lingering = rememberLingeringTasks()
    val rowActions = remember(actions, lingering) { lingering.wrap(actions) }
    val inList = remember(tasks, list.id) { tasks.filter { it.listId == list.id } }
    val pending = lingering.pending(inList)
    val completed = lingering.completed(inList)
    val isEditing = editing && pending.isNotEmpty()
    val order = rememberReorderList(pending.map { it.id }, "pending:", actions.reorder)
    val reorder = rememberReorderState(state, order)

    LazyColumn(state = state, contentPadding = contentPadding, modifier = Modifier.fillMaxSize()) {
        item(key = "back") {
            Row(
                Modifier.padding(top = 4.dp).heightIn(min = 40.dp).clip(RoundedCornerShape(10.dp)).clickable(onClickLabel = "Back to Tasks") { actions.openList(null) }.padding(end = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                MinkIcon(R.drawable.ic_chevron_left, colors.accentText, 20.dp)
                Text("Tasks", fontSize = 16.sp, fontWeight = FontWeight.Medium, color = colors.accentText)
            }
        }
        item(key = "header") {
            ScreenHeader(
                title = list.name,
                eyebrow = "List",
                actions = {
                    if (pending.isNotEmpty()) PillButton(if (isEditing) "Done" else "Edit", { editing = !editing }, variant = ButtonVariant.TERTIARY)
                    CircleIconButton(R.drawable.ic_pencil, "Rename or delete ${list.name}", { actions.editList(list.id) }, variant = IconButtonVariant.SURFACE, iconSize = 18.dp)
                },
            )
        }
        if (inList.isEmpty()) {
            item(key = "empty") {
                MinkCard(Modifier.fillMaxWidth()) {
                    EmptyState(
                        icon = R.drawable.ic_list_todo,
                        title = "No tasks in this list",
                        message = "Tasks you add here stay in this list.",
                        action = { PillButton("Add a task", { actions.addTask(list.id) }, icon = R.drawable.ic_plus) },
                    )
                }
            }
        } else {
            pendingSection(
                prefix = "pending:", title = "To do", tasks = order.orderedFrom(pending), today = today, editing = isEditing,
                reorder = reorder, listNames = null, actions = rowActions,
                empty = { NoteCard(R.drawable.ic_circle_check, "All caught up. Nothing left to do.") },
                topPadding = 8.dp,
            )
        }
        completedSection("done:", completed, showCompleted, { showCompleted = !showCompleted }, today, null, rowActions)
    }
}

fun ReorderList.orderedFrom(tasks: List<TaskItem>): List<TaskItem> {
    val byId = tasks.associateBy { it.id }
    val ordered = order.mapNotNull { byId[it] }
    return if (ordered.size == tasks.size) ordered else tasks
}

@JvmName("orderedLists")
fun ReorderList.orderedFrom(lists: List<TaskList>): List<TaskList> {
    val byId = lists.associateBy { it.id }
    val ordered = order.mapNotNull { byId[it] }
    return if (ordered.size == lists.size) ordered else lists
}

/** Pending tasks of one view, in the user's own order, with drag handles in Edit mode. */
fun LazyListScope.pendingSection(
    prefix: String,
    title: String,
    tasks: List<TaskItem>,
    today: String,
    editing: Boolean,
    reorder: ReorderState,
    listNames: Map<String, String>?,
    actions: TaskActions,
    empty: @Composable () -> Unit,
    topPadding: androidx.compose.ui.unit.Dp = 16.dp,
) {
    item(key = "$prefix-title") {
        SectionTitle(if (editing && tasks.size > 1) "$title · drag to reorder" else title, Modifier.padding(top = topPadding))
    }
    if (tasks.isEmpty()) {
        item(key = "$prefix-empty") { empty() }
        return
    }
    itemsIndexed(tasks, key = { _, task -> prefix + task.id }) { index, task ->
        // A finished row fades out and the rows below slide up into its place. Not
        // while reordering: the drag moves rows itself.
        Box(if (editing) Modifier else Modifier.animateItem(fadeInSpec = tween(180), placementSpec = tween(260, easing = FastOutSlowInEasing), fadeOutSpec = tween(200))) {
            TaskRowItem(task, prefix + task.id, GroupPosition.of(index, tasks.size), today, editing, reorder, listNames, actions)
        }
    }
}

/** Completed tasks at the bottom, collapsed by default. */
@OptIn(ExperimentalFoundationApi::class)
fun LazyListScope.completedSection(
    prefix: String,
    tasks: List<TaskItem>,
    expanded: Boolean,
    onToggle: () -> Unit,
    today: String,
    listNames: Map<String, String>?,
    actions: TaskActions,
) {
    if (tasks.isEmpty()) return
    item(key = "$prefix-title") {
        val colors = Mink.colors
        val rotation by animateFloatAsState(if (expanded) 0f else -90f, tween(200), label = "chevron")
        Row(Modifier.fillMaxWidth().padding(top = 32.dp, bottom = 4.dp).animateItem(), verticalAlignment = Alignment.CenterVertically) {
            Row(
                Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(onClickLabel = if (expanded) "Collapse" else "Expand", onClick = onToggle)
                    .padding(horizontal = 4.dp, vertical = 8.dp)
                    .semantics {
                        heading()
                        stateDescription = if (expanded) "Expanded" else "Collapsed"
                    },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("COMPLETED", style = MinkType.sectionTitle, color = colors.text2)
                MinkIcon(R.drawable.ic_chevron_down, colors.text2, 15.dp, Modifier.padding(start = 4.dp).rotate(rotation))
            }
            Spacer(Modifier.weight(1f))
            AnimatedVisibility(expanded, enter = fadeIn(), exit = fadeOut()) {
                PillButton("Clear", { actions.clearCompleted(tasks.map { it.id }.toSet()) }, variant = ButtonVariant.TERTIARY, small = true)
            }
        }
    }
    if (expanded) {
        itemsIndexed(tasks, key = { _, task -> prefix + task.id }) { index, task ->
            Box(Modifier.animateItem(fadeInSpec = tween(180), fadeOutSpec = tween(120))) {
                TaskRowItem(task, prefix + task.id, GroupPosition.of(index, tasks.size), today, false, null, listNames, actions)
            }
        }
    }
}

@Composable
private fun TaskRowItem(
    task: TaskItem,
    key: String,
    position: GroupPosition,
    today: String,
    editing: Boolean,
    reorder: ReorderState?,
    listNames: Map<String, String>?,
    actions: TaskActions,
) {
    val colors = Mink.colors
    Box(
        Modifier
            .then(if (editing && reorder != null) Modifier.reorderable(reorder, key) else Modifier)
            .groupedCard(position, colors, background = taskTint(task, colors), separatorInset = 12.dp + 44.dp + 4.dp),
    ) {
        TaskRow(task, today, listNames?.get(task.listId ?: ""), editing, if (editing) reorder else null, key, actions)
    }
}

/** Priority tint over the whole row: red, yellow, blue; paler once done. */
fun taskTint(task: TaskItem, colors: MinkColors): Color {
    val tint = when (task.priority) {
        Priority.HIGH -> colors.priorityHighSoft
        Priority.MEDIUM -> colors.priorityMediumSoft
        Priority.LOW -> colors.priorityLowSoft
        null -> return colors.surface
    }
    return if (task.isDone) androidx.compose.ui.graphics.lerp(colors.surface, tint, 0.45f) else tint
}

@Composable
fun TaskRow(
    task: TaskItem,
    today: String,
    listName: String?,
    editing: Boolean,
    reorder: ReorderState?,
    key: String,
    actions: TaskActions,
) {
    val colors = Mink.colors
    val due = TaskRules.formatDue(task, today)
    val overdue = TaskRules.isOverdue(task, today)
    val background by animateColorAsState(taskTint(task, colors), tween(200), label = "tint")
    // The strike-through draws across the name from the left when the task is ticked
    // off (and back when undone); an already completed task starts struck through.
    val strike by animateFloatAsState(if (task.isDone) 1f else 0f, tween(320, delayMillis = if (task.isDone) 80 else 0, easing = FastOutSlowInEasing), label = "strike")
    val titleColor by animateColorAsState(if (task.isDone) colors.text3 else colors.text, tween(240), label = "title")
    var titleLayout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val description = listOfNotNull(
        task.name,
        if (task.isDone) "Completed" else "Not completed",
        due?.let { "Due $it${if (overdue) ", overdue" else ""}" },
        task.priority?.let { "${it.label} priority" },
        listName?.let { "In $it" },
        if (task.notes.isNotEmpty()) "Has notes" else null,
    ).joinToString(". ")

    val content: @Composable () -> Unit = {
        Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 12.dp, end = if (reorder != null) 0.dp else 16.dp), verticalAlignment = Alignment.CenterVertically) {
            TaskCheck(task.isDone, Modifier.padding(9.dp))
            Column(Modifier.weight(1f).padding(start = 4.dp, top = 8.dp, bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    task.name,
                    style = MinkType.rowTitle,
                    color = titleColor,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    onTextLayout = { titleLayout = it },
                    modifier = Modifier.drawWithContent {
                        drawContent()
                        val layout = titleLayout
                        if (strike > 0f && layout != null && layout.lineCount > 0) {
                            val y = (layout.getLineTop(0) + layout.getLineBottom(0)) / 2 + 1.dp.toPx()
                            val end = layout.getLineRight(0)
                            drawLine(titleColor, Offset(0f, y), Offset(end * strike, y), strokeWidth = 1.5.dp.toPx())
                        }
                    },
                )
                if (due != null || listName != null || task.notes.isNotEmpty()) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        val metaAlpha = if (task.isDone) 0.7f else 1f
                        if (due != null) {
                            val tone = if (overdue) colors.danger else colors.text2
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                MinkIcon(R.drawable.ic_calendar_days, tone.copy(alpha = metaAlpha), 12.dp)
                                Text(" $due", style = MinkType.rowMeta.copy(fontWeight = if (overdue) FontWeight.Medium else FontWeight.Normal), color = tone.copy(alpha = metaAlpha), maxLines = 1)
                            }
                        }
                        if (listName != null) {
                            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f, fill = false)) {
                                MinkIcon(R.drawable.ic_list, colors.text2.copy(alpha = metaAlpha), 12.dp)
                                Text(" $listName", style = MinkType.rowMeta, color = colors.text2.copy(alpha = metaAlpha), maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                        if (task.notes.isNotEmpty()) MinkIcon(R.drawable.ic_notebook_text, colors.text3, 13.dp)
                    }
                }
            }
            if (reorder != null) ReorderHandle(reorder, key, task.name)
        }
    }

    if (editing) {
        Box(Modifier.fillMaxWidth().clickable(onClickLabel = "Edit") { actions.edit(task.id) }.semantics { contentDescription = "Edit $description" }) { content() }
        return
    }
    SwipeRow(
        right = SwipeAction(if (task.isDone) "Not done" else "Done", if (task.isDone) R.drawable.ic_undo_2 else R.drawable.ic_check, colors.accent) { actions.toggle(task.id, !task.isDone) },
        left = if (task.isDone) {
            SwipeAction("Delete", R.drawable.ic_trash_2, colors.danger) { actions.delete(task.id) }
        } else {
            SwipeAction("Postpone", R.drawable.ic_calendar_clock, colors.priorityMedium) { actions.postpone(task.id) }
        },
        background = background,
        onClick = { actions.toggle(task.id, !task.isDone) },
        onLongClick = { actions.edit(task.id) },
        clickLabel = if (task.isDone) "Mark not done" else "Mark done",
        modifier = Modifier.semantics {
            contentDescription = description
            stateDescription = if (task.isDone) "Done" else "Not done"
        },
    ) { content() }
}
