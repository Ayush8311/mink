package com.ayush8311.habit.testing

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.MinkDatabase
import com.ayush8311.habit.data.sync.AuthManager
import com.ayush8311.habit.data.sync.Session
import com.ayush8311.habit.data.sync.SupabaseApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import java.io.IOException
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

fun appContext(): Context = ApplicationProvider.getApplicationContext()

fun inMemoryDb(): MinkDatabase =
    Room.inMemoryDatabaseBuilder(appContext(), MinkDatabase::class.java).allowMainThreadQueries().build()

/** A clock tests move by hand. */
class TestClock(var now: Long = 1_800_000_000_000L) : () -> Long {
    override fun invoke(): Long = now
    fun advance(ms: Long) { now += ms }
}

const val USER_A = "00000000-0000-4000-8000-00000000000a"
const val USER_B = "00000000-0000-4000-8000-00000000000b"

/** One app install: its own database and repository, signed in as [userId] against [server]. */
class Device(val server: FakeSupabase, userId: String?, val clock: TestClock = TestClock()) {
    val db = inMemoryDb()
    val repository = MinkRepository(db, clock)
    val api = SupabaseApi("https://test.supabase.invalid", "sb_publishable_test", server.client())
    val auth: AuthManager

    init {
        val prefs = appContext().getSharedPreferences(AuthManager.PREFS, Context.MODE_PRIVATE)
        val edit = prefs.edit().clear()
        if (userId != null) {
            val session = Session(FakeSupabase.tokenFor(userId), "refresh", Long.MAX_VALUE / 2, userId, "$userId@mink.test")
            edit.putString("session", Json.encodeToString(Session.serializer(), session))
        }
        edit.commit()
        auth = AuthManager(appContext(), api)
    }

    fun close() = db.close()
}

/**
 * An in-process stand-in for Supabase's PostgREST, enforcing the same rules as
 * supabase/migrations: rows belong to the token's user (RLS), last writer wins by
 * updated_at, and tombstones are sticky. No network is used.
 */
class FakeSupabase {
    /** table → primary key → row (as the server stores it, with server_updated_at). */
    val tables = HashMap<String, LinkedHashMap<String, JsonObject>>()
    @Volatile var offline = false
    /** Rows the server refuses (400), e.g. a check constraint. */
    @Volatile var refuse: (table: String, row: JsonObject) -> Boolean = { _, _ -> false }
    /** Runs while an upsert is in flight, before it is applied. */
    @Volatile var onUpsert: (table: String) -> Unit = {}
    /** Runs while a read is in flight, before it is answered. */
    @Volatile var onGet: (table: String) -> Unit = {}
    val requests = mutableListOf<String>()
    private var serverTime = Instant.parse("2026-10-24T00:00:00Z")

    fun client(): OkHttpClient = OkHttpClient.Builder().addInterceptor(Interceptor { handle(it) }).build()

    fun rows(table: String, userId: String = USER_A): List<JsonObject> =
        tables[table].orEmpty().values.filter { it.str("user_id") == userId }

    fun row(table: String, id: String, userId: String = USER_A): JsonObject? = tables[table]?.get("$userId|$id")

    /** Writes a row as another device would (through the same guard). */
    @Synchronized
    fun write(table: String, row: JsonObject) {
        apply(table, row)
    }

    @Synchronized
    private fun handle(chain: Interceptor.Chain): Response {
        val request = chain.request()
        if (offline) throw IOException("offline (test)")
        requests += "${request.method} ${request.url}"
        val table = request.url.pathSegments.last()
        val userId = request.header("Authorization")?.removePrefix("Bearer ")?.let(::userFor)
            ?: return respond(chain, 401, """{"code":"PGRST301","message":"JWT invalid"}""")
        return when (request.method) {
            "POST" -> {
                val body = Buffer().also { request.body!!.writeTo(it) }.readUtf8()
                val rows = Json.parseToJsonElement(body).jsonArray.map { it.jsonObject }
                // RLS: a row for another user is rejected (with check).
                if (rows.any { it.str("user_id") != userId }) {
                    return respond(chain, 403, """{"code":"42501","message":"new row violates row-level security policy"}""")
                }
                // PostgREST applies a batch atomically: one bad row fails all of it.
                if (rows.any { refuse(table, it) }) {
                    return respond(chain, 400, """{"code":"23514","message":"violates check constraint"}""")
                }
                onUpsert(table)
                rows.forEach { apply(table, it) }
                respond(chain, 201, "")
            }
            "GET" -> {
                val url = request.url
                if (url.queryParameter("select") == "*") onGet(table)
                var result = rows(table, userId)
                if (url.queryParameter("deleted") == "eq.false") result = result.filter { it.bool("deleted") != true }
                url.queryParameter("server_updated_at")?.removePrefix("gte.")?.let { since ->
                    val from = OffsetDateTime.parse(since.replace("Z", "+00:00")).toInstant()
                    result = result.filter { !OffsetDateTime.parse(it.str("server_updated_at")!!).toInstant().isBefore(from) }
                }
                result = result.sortedBy { it.str("server_updated_at") }
                val offset = url.queryParameter("offset")?.toInt() ?: 0
                val limit = url.queryParameter("limit")?.toInt() ?: Int.MAX_VALUE
                respond(chain, 200, JsonArray(result.drop(offset).take(limit)).toString())
            }
            else -> respond(chain, 405, """{"message":"no DELETE policy"}""")
        }
    }

    private fun apply(table: String, incoming: JsonObject) {
        val store = tables.getOrPut(table) { LinkedHashMap() }
        val key = keyOf(table, incoming)
        val old = store[key]
        var row = incoming
        if (old != null) {
            val oldUpdated = old.long("updated_at")!!
            val newUpdated = incoming.long("updated_at")!!
            if (table in TOMBSTONE_TABLES) {
                if (old.bool("deleted") == true) return // deleted stays deleted
                val deleting = incoming.bool("deleted") == true
                if (newUpdated < oldUpdated && !deleting) return
                if (deleting && newUpdated < oldUpdated) row = JsonObject(incoming + ("updated_at" to JsonPrimitive(oldUpdated)))
            } else if (newUpdated < oldUpdated) {
                return
            }
        }
        serverTime = serverTime.plusSeconds(1)
        store[key] = JsonObject(row + ("server_updated_at" to JsonPrimitive(ISO.format(serverTime))))
    }

    private fun respond(chain: Interceptor.Chain, code: Int, body: String) = Response.Builder()
        .request(chain.request()).protocol(Protocol.HTTP_1_1).code(code).message("test")
        .body(body.toResponseBody("application/json".toMediaType())).build()

    companion object {
        private val TOMBSTONE_TABLES = setOf("habits", "task_lists", "tasks")
        private val ISO = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSSSSSxxx").withZone(ZoneOffset.UTC)

        fun tokenFor(userId: String) = "token-$userId"
        fun userFor(token: String) = token.removePrefix("token-").takeIf { token.startsWith("token-") }

        fun keyOf(table: String, row: JsonObject): String {
            val user = row.str("user_id")
            return when (table) {
                "habit_completions" -> "$user|${row.str("habit_id")}|${row.str("day")}"
                "user_settings" -> "$user|${row.str("key")}"
                else -> "$user|${row.str("id")}"
            }
        }

        fun task(id: String, name: String, updatedAt: Long, userId: String = USER_A, deleted: Boolean = false, completedAt: Long? = null, dueDate: String? = null) =
            buildJsonObject {
                put("user_id", userId); put("id", id); put("list_id", null as String?); put("name", name); put("notes", "")
                put("due_date", dueDate); put("due_time", null as String?); put("priority", null as String?)
                put("completed_at", completedAt); put("created_at", 1L); put("position", 0.0); put("deleted", deleted); put("updated_at", updatedAt)
            }

        fun habit(id: String, name: String, updatedAt: Long, userId: String = USER_A, deleted: Boolean = false) = buildJsonObject {
            put("user_id", userId); put("id", id); put("name", name); put("icon", "book"); put("emoji", null as String?)
            put("color", "sage"); put("created_on", "2026-10-01"); put("schedule", null as String?); put("position", 0.0)
            put("deleted", deleted); put("updated_at", updatedAt)
        }

        fun completion(habitId: String, day: String, done: Boolean, updatedAt: Long, userId: String = USER_A) = buildJsonObject {
            put("user_id", userId); put("habit_id", habitId); put("day", day); put("done", done); put("updated_at", updatedAt)
        }
    }
}

fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull
fun JsonObject.long(key: String): Long? = (this[key] as? JsonPrimitive)?.longOrNull
fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull
