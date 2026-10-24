package com.ayush8311.habit.data.sync

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** A signed-in Supabase session. Stored only in this app's private, non-backed-up storage. */
@Serializable
data class Session(
    val accessToken: String,
    val refreshToken: String,
    /** Epoch seconds. */
    val expiresAt: Long,
    val userId: String,
    val email: String,
)

/** The server answered with an error (as opposed to the network failing). */
class ApiException(val status: Int, val code: String?, override val message: String) : Exception(message) {
    val isAuthError get() = status == 401 || code == "PGRST301" || code == "PGRST303"
}

/**
 * A deliberately small Supabase client: email/password auth (GoTrue), PostgREST
 * reads and upserts, nothing else. Only the project URL and the publishable key are
 * known to the app; every data request carries the user's access token, so Row
 * Level Security decides what it may read and write.
 */
class SupabaseApi(
    private val baseUrl: String,
    private val publishableKey: String,
    val http: OkHttpClient = defaultClient(),
) {
    val isConfigured: Boolean get() = baseUrl.startsWith("https://") && publishableKey.isNotBlank()
    val realtimeUrl: String get() = baseUrl.replaceFirst("https://", "wss://").trimEnd('/') + "/realtime/v1/websocket?apikey=$publishableKey&vsn=1.0.0"
    val key: String get() = publishableKey

    private val json = Json { ignoreUnknownKeys = true }
    private val jsonType = "application/json".toMediaType()

    // ── Auth ────────────────────────────────────────────────────────────────

    sealed interface SignUpResult {
        data class SignedIn(val session: Session) : SignUpResult
        /** Email confirmation is on for the project: the user must click the emailed link first. */
        data class ConfirmEmail(val email: String) : SignUpResult
    }

    suspend fun signUp(email: String, password: String): SignUpResult {
        val body = buildJsonObject { put("email", email); put("password", password) }
        val response = call(authRequest("/auth/v1/signup", body.toString()))
        val obj = json.parseToJsonElement(response).jsonObject
        return if (obj["access_token"] != null) SignUpResult.SignedIn(parseSession(obj)) else SignUpResult.ConfirmEmail(email)
    }

    suspend fun signIn(email: String, password: String): Session {
        val body = buildJsonObject { put("email", email); put("password", password) }
        return parseSession(json.parseToJsonElement(call(authRequest("/auth/v1/token?grant_type=password", body.toString()))).jsonObject)
    }

    suspend fun refresh(refreshToken: String): Session {
        val body = buildJsonObject { put("refresh_token", refreshToken) }
        return parseSession(json.parseToJsonElement(call(authRequest("/auth/v1/token?grant_type=refresh_token", body.toString()))).jsonObject)
    }

    suspend fun signOut(accessToken: String) {
        val request = Request.Builder()
            .url("$baseUrl/auth/v1/logout?scope=local")
            .header("apikey", publishableKey)
            .header("Authorization", "Bearer $accessToken")
            .post(ByteArray(0).toRequestBody(null))
            .build()
        call(request)
    }

    private fun authRequest(path: String, body: String) = Request.Builder()
        .url(baseUrl.trimEnd('/') + path)
        .header("apikey", publishableKey)
        .post(body.toRequestBody(jsonType))
        .build()

    private fun parseSession(obj: JsonObject): Session {
        val user = obj["user"]?.jsonObject ?: throw ApiException(500, null, "No user in the server's answer")
        val expiresIn = (obj["expires_in"] as? JsonPrimitive)?.longOrNull ?: 3600
        val expiresAt = (obj["expires_at"] as? JsonPrimitive)?.longOrNull ?: (System.currentTimeMillis() / 1000 + expiresIn)
        return Session(
            accessToken = obj.string("access_token") ?: throw ApiException(500, null, "No access token"),
            refreshToken = obj.string("refresh_token") ?: throw ApiException(500, null, "No refresh token"),
            expiresAt = expiresAt,
            userId = user.string("id") ?: throw ApiException(500, null, "No user id"),
            email = user.string("email") ?: "",
        )
    }

    // ── Data ────────────────────────────────────────────────────────────────

    /** Insert-or-update by primary key. Idempotent: retrying a push never duplicates. */
    suspend fun upsert(table: String, onConflict: String, rows: JsonArray, accessToken: String) {
        if (rows.isEmpty()) return
        val url = "$baseUrl/rest/v1/$table".toHttpUrl().newBuilder().addQueryParameter("on_conflict", onConflict).build()
        val request = Request.Builder()
            .url(url)
            .header("apikey", publishableKey)
            .header("Authorization", "Bearer $accessToken")
            .header("Prefer", "resolution=merge-duplicates,return=minimal")
            .post(rows.toString().toRequestBody(jsonType))
            .build()
        call(request)
    }

    /** Rows of [table] changed at or after [sinceIso] (all rows when null), oldest first. */
    suspend fun changedSince(table: String, sinceIso: String?, offset: Int, limit: Int, accessToken: String): JsonArray {
        val builder = "$baseUrl/rest/v1/$table".toHttpUrl().newBuilder()
            .addQueryParameter("select", "*")
            .addQueryParameter("order", "server_updated_at.asc")
            .addQueryParameter("offset", offset.toString())
            .addQueryParameter("limit", limit.toString())
        if (sinceIso != null) builder.addQueryParameter("server_updated_at", "gte.$sinceIso")
        val request = Request.Builder()
            .url(builder.build())
            .header("apikey", publishableKey)
            .header("Authorization", "Bearer $accessToken")
            .get()
            .build()
        return json.parseToJsonElement(call(request)).jsonArray
    }

    suspend fun hasAnyRow(table: String, accessToken: String): Boolean {
        val url = "$baseUrl/rest/v1/$table".toHttpUrl().newBuilder()
            .addQueryParameter("select", "user_id")
            .addQueryParameter("deleted", "eq.false")
            .addQueryParameter("limit", "1")
            .build()
        val request = Request.Builder().url(url)
            .header("apikey", publishableKey)
            .header("Authorization", "Bearer $accessToken")
            .get().build()
        return json.parseToJsonElement(call(request)).jsonArray.isNotEmpty()
    }

    // ── Transport ───────────────────────────────────────────────────────────

    private suspend fun call(request: Request): String = withContext(Dispatchers.IO) {
        val response = http.newCall(request).await()
        response.use {
            val text = it.body?.string().orEmpty()
            if (!it.isSuccessful) throw toApiException(it.code, text)
            text
        }
    }

    private fun toApiException(status: Int, text: String): ApiException {
        val obj = try {
            json.parseToJsonElement(text).jsonObject
        } catch (_: Exception) {
            null
        }
        val code = obj?.string("code") ?: obj?.string("error_code") ?: obj?.string("error")
        val message = obj?.string("msg") ?: obj?.string("message") ?: obj?.string("error_description") ?: "Request failed ($status)"
        return ApiException(status, code, message)
    }

    private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull

    companion object {
        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .pingInterval(20, TimeUnit.SECONDS)
            .build()
    }
}

/** OkHttp call as a cancellable suspension (never blocks the calling thread). */
suspend fun Call.await(): Response = suspendCancellableCoroutine { continuation ->
    continuation.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) {
            if (continuation.isActive) continuation.resumeWithException(e)
        }

        override fun onResponse(call: Call, response: Response) {
            continuation.resume(response)
        }
    })
}
