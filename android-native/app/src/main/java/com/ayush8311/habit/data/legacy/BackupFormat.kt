package com.ayush8311.habit.data.legacy

import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.domain.HabitOptions
import com.ayush8311.habit.domain.Priority
import com.ayush8311.habit.domain.Schedule
import com.ayush8311.habit.domain.TaskRules
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/**
 * The web app's saved-state / backup JSON (src/lib/storage.js, src/lib/backup.js):
 *
 *   { version: 1, habits: [...], completions: { habitId: { "YYYY-MM-DD": true } },
 *     tasks: [...], taskLists: [...], preferences: { theme, ... } }
 *
 * Parsing validates everything exactly like the web app's sanitizeState, so a
 * corrupt or hand-edited entry is dropped instead of crashing or being half-read.
 * The same format is used for the Android app's own Export / Import backup.
 */
object BackupFormat {
    const val SCHEMA_VERSION = 1

    data class LegacyHabit(
        val id: String, val name: String, val icon: String, val emoji: String?, val color: String,
        val createdOn: String?, val schedule: List<Int>?,
    )

    data class LegacyTask(
        val id: String, val name: String, val notes: String, val dueDate: String?, val dueTime: String?,
        val priority: String?, val completedAt: Long?, val createdAt: Long, val listId: String?,
    )

    data class LegacyList(val id: String, val name: String, val createdAt: Long)

    data class State(
        val habits: List<LegacyHabit>,
        val completions: Map<String, Set<String>>,
        val tasks: List<LegacyTask>,
        val taskLists: List<LegacyList>,
        /** Preference key → JSON value, known keys and values only. */
        val preferences: Map<String, String>,
        val hasTasks: Boolean,
        val hasTaskLists: Boolean,
        val hasPreferences: Boolean,
    )

    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    private fun JsonElement?.str(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
    private fun JsonElement?.num(): Double? = (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
    private fun JsonElement?.obj(): JsonObject? = this as? JsonObject
    private fun JsonElement?.arr(): JsonArray? = this as? JsonArray

    private fun timestamp(value: JsonElement?): Long? = value.num()?.takeIf { it.isFinite() && it > 0 }?.toLong()

    /** null when the text isn't MINK data (or was written by a newer schema version). */
    fun parse(text: String): State? {
        val root = try {
            json.parseToJsonElement(text).obj()
        } catch (_: Exception) {
            null
        } ?: return null
        val version = (root["version"] as? JsonPrimitive)?.intOrNull ?: 1
        if (version > SCHEMA_VERSION) return null
        val habitsJson = root["habits"].arr() ?: return null

        val seen = HashSet<String>()
        val habits = habitsJson.mapNotNull { element ->
            val o = element.obj() ?: return@mapNotNull null
            val id = o["id"].str()?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val name = o["name"].str()?.trim()?.take(HabitOptions.MAX_NAME)?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            if (!seen.add(id)) return@mapNotNull null
            val icon = o["icon"].str()?.takeIf { HabitOptions.isIcon(it) } ?: HabitOptions.DEFAULT_ICON
            LegacyHabit(
                id = id,
                name = name,
                icon = icon,
                emoji = o["emoji"].str()?.takeIf { HabitOptions.isEmoji(it) },
                color = HabitOptions.normalizeColor(o["color"].str()),
                createdOn = o["createdAt"].str()?.takeIf { Dates.isDateKey(it) },
                schedule = o["schedule"].arr()?.mapNotNull { (it as? JsonPrimitive)?.intOrNull }?.let { Schedule.normalize(it) },
            )
        }

        val source = root["completions"].obj()
        val completions = habits.associate { habit ->
            val record = source?.get(habit.id).obj()
            habit.id to (record?.filter { (key, value) -> (value as? JsonPrimitive)?.booleanOrNull == true && Dates.isDateKey(key) }?.keys ?: emptySet())
        }

        val listSeen = HashSet<String>()
        val lists = root["taskLists"].arr()?.mapNotNull { element ->
            val o = element.obj() ?: return@mapNotNull null
            val id = o["id"].str()?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val name = o["name"].str()?.trim()?.take(TaskRules.MAX_LIST_NAME)?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            if (!listSeen.add(id)) return@mapNotNull null
            LegacyList(id, name, timestamp(o["createdAt"]) ?: 0)
        } ?: emptyList()

        val taskSeen = HashSet<String>()
        val tasks = root["tasks"].arr()?.mapNotNull { element ->
            val o = element.obj() ?: return@mapNotNull null
            val id = o["id"].str()?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val name = o["name"].str()?.trim()?.take(TaskRules.MAX_TASK_NAME)?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            if (!taskSeen.add(id)) return@mapNotNull null
            val dueDate = o["dueDate"].str()?.takeIf { Dates.isDateKey(it) }
            LegacyTask(
                id = id,
                name = name,
                notes = o["notes"].str()?.take(TaskRules.MAX_TASK_NOTES) ?: "",
                dueDate = dueDate,
                dueTime = o["dueTime"].str()?.takeIf { dueDate != null && TaskRules.isTime(it) },
                priority = Priority.from(o["priority"].str())?.id,
                completedAt = timestamp(o["completedAt"]),
                createdAt = timestamp(o["createdAt"]) ?: 0,
                // A list that doesn't exist means "no list", exactly like withValidList.
                listId = o["listId"].str()?.takeIf { it in listSeen },
            )
        } ?: emptyList()

        val prefs = root["preferences"].obj()
        val preferences = buildMap {
            fun keep(key: String, allowed: Set<String>) {
                prefs?.get(key).str()?.takeIf { it in allowed }?.let { put(key, "\"$it\"") }
            }
            keep("theme", setOf("light", "dark", "system"))
            keep("pageLayout", setOf("separate", "combined"))
            keep("combinedOrder", setOf("tasks-first", "habits-first"))
            keep("openingPage", setOf("tasks", "today"))
            keep("addBarOrder", setOf("habits-first", "tasks-first"))
            keep("pageOrder", setOf("tasks-first", "habits-first"))
            keep("sections", setOf("both", "habits", "tasks"))
            keep("taskRetention", setOf("never", "1d", "2d", "7d", "30d"))
            keep("splitOrder", setOf("tasks-habits", "habits-tasks"))
            (prefs?.get("splitLandscape") as? JsonPrimitive)?.booleanOrNull?.let { put("splitLandscape", it.toString()) }
            (prefs?.get("retentionSince") as? JsonPrimitive)?.longOrNull?.let { put("retentionSince", it.toString()) }
        }

        return State(
            habits = habits,
            completions = completions,
            tasks = tasks,
            taskLists = lists,
            preferences = preferences,
            hasTasks = root["tasks"] is JsonArray,
            hasTaskLists = root["taskLists"] is JsonArray,
            hasPreferences = prefs != null,
        )
    }

    /** The current data in the web app's backup format (importable by both apps). */
    fun serialize(
        habits: List<com.ayush8311.habit.domain.Habit>,
        completions: Map<String, Set<String>>,
        tasks: List<com.ayush8311.habit.domain.TaskItem>,
        lists: List<com.ayush8311.habit.domain.TaskList>,
        preferences: Map<String, String>,
    ): String {
        val root = buildJsonObject {
            put("version", SCHEMA_VERSION)
            put("habits", buildJsonArray {
                habits.forEach { h ->
                    add(buildJsonObject {
                        put("id", h.id)
                        put("name", h.name)
                        put("icon", h.icon)
                        put("emoji", h.emoji?.let { JsonPrimitive(it) } ?: JsonNull)
                        put("color", h.color)
                        put("createdAt", h.createdOn?.let { JsonPrimitive(it) } ?: JsonNull)
                        put("schedule", h.schedule?.let { s -> JsonArray(s.map { JsonPrimitive(it) }) } ?: JsonNull)
                    })
                }
            })
            put("completions", JsonObject(habits.associate { h ->
                h.id to JsonObject((completions[h.id] ?: emptySet()).sorted().associateWith { JsonPrimitive(true) })
            }))
            put("tasks", buildJsonArray {
                tasks.forEach { t ->
                    add(buildJsonObject {
                        put("id", t.id)
                        put("name", t.name)
                        put("notes", t.notes)
                        put("dueDate", t.dueDate?.let { JsonPrimitive(it) } ?: JsonNull)
                        put("dueTime", t.dueTime?.let { JsonPrimitive(it) } ?: JsonNull)
                        put("priority", t.priority?.let { JsonPrimitive(it.id) } ?: JsonNull)
                        put("completedAt", t.completedAt?.let { JsonPrimitive(it) } ?: JsonNull)
                        put("createdAt", t.createdAt)
                        t.listId?.let { put("listId", it) }
                    })
                }
            })
            put("taskLists", buildJsonArray {
                lists.forEach { l -> add(buildJsonObject { put("id", l.id); put("name", l.name); put("createdAt", l.createdAt) }) }
            })
            put("preferences", JsonObject(preferences.mapValues { (_, value) ->
                try {
                    json.parseToJsonElement(value)
                } catch (_: Exception) {
                    JsonPrimitive(value)
                }
            }))
        }
        return root.toString()
    }

    fun preferenceValue(element: JsonElement?): String? = (element as? JsonPrimitive)?.contentOrNull
}
