package com.ayush8311.habit.data.sync

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.util.concurrent.atomic.AtomicInteger

/**
 * Supabase Realtime (Phoenix channels over a WebSocket), used only as a hint:
 * any change to this user's rows triggers a normal pull. Correctness never depends
 * on it; when the connection drops, the next sync (foreground, reconnect, periodic
 * job) recovers anything missed. Runs only while the app is in the foreground.
 */
class RealtimeClient(
    private val api: SupabaseApi,
    private val auth: AuthManager,
    private val scope: CoroutineScope,
    private val onChange: () -> Unit,
) {
    private var socket: WebSocket? = null
    private var heartbeat: Job? = null
    private var reconnect: Job? = null
    private val ref = AtomicInteger(1)
    @Volatile private var wanted = false
    private var backoffMs = 2_000L

    fun start() {
        wanted = true
        if (socket == null) connect()
    }

    fun stop() {
        wanted = false
        reconnect?.cancel()
        heartbeat?.cancel()
        socket?.close(1000, "background")
        socket = null
    }

    private fun connect() {
        if (!api.isConfigured) return
        scope.launch {
            val token = try {
                auth.accessToken()
            } catch (_: Exception) {
                null
            }
            val userId = auth.userId
            if (token == null || userId == null || !wanted) return@launch
            val request = Request.Builder().url(api.realtimeUrl).build()
            socket = api.http.newWebSocket(request, Listener(token, userId))
        }
    }

    private inner class Listener(private val token: String, private val userId: String) : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) {
            backoffMs = 2_000L
            val changes = buildJsonArray {
                for (table in TABLES) add(buildJsonObject {
                    put("event", "*"); put("schema", "public"); put("table", table); put("filter", "user_id=eq.$userId")
                })
            }
            val join = buildJsonObject {
                put("topic", "realtime:mink-$userId")
                put("event", "phx_join")
                put("ref", ref.getAndIncrement().toString())
                put("payload", buildJsonObject {
                    put("config", buildJsonObject {
                        put("broadcast", buildJsonObject { put("self", false) })
                        put("presence", buildJsonObject { put("key", "") })
                        put("postgres_changes", changes)
                    })
                    put("access_token", token)
                })
            }
            webSocket.send(join.toString())
            heartbeat?.cancel()
            heartbeat = scope.launch {
                while (isActive) {
                    delay(25_000)
                    webSocket.send(buildJsonObject {
                        put("topic", "phoenix"); put("event", "heartbeat"); put("payload", buildJsonObject {}); put("ref", ref.getAndIncrement().toString())
                    }.toString())
                }
            }
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            val event = try {
                (Json.parseToJsonElement(text).jsonObject["event"] as? JsonPrimitive)?.content
            } catch (_: Exception) {
                null
            }
            if (event == "postgres_changes") onChange()
        }

        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) = scheduleReconnect(webSocket)
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = scheduleReconnect(webSocket)
    }

    private fun scheduleReconnect(closed: WebSocket) {
        if (socket !== closed) return
        socket = null
        heartbeat?.cancel()
        if (!wanted) return
        reconnect?.cancel()
        reconnect = scope.launch {
            delay(backoffMs)
            backoffMs = (backoffMs * 2).coerceAtMost(60_000)
            if (wanted && socket == null) {
                // Changes made while disconnected are recovered by a normal pull.
                onChange()
                connect()
            }
        }
    }

    companion object {
        private val TABLES = listOf("habits", "habit_completions", "task_lists", "tasks", "user_settings")
    }
}
