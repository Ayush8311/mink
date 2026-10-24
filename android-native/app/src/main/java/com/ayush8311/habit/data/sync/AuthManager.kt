package com.ayush8311.habit.data.sync

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import java.io.IOException

sealed interface AuthState {
    data object SignedOut : AuthState
    data class SignedIn(val userId: String, val email: String) : AuthState
    /** The session can no longer be refreshed (e.g. password changed elsewhere). Data stays; sign in again. */
    data class Expired(val userId: String, val email: String) : AuthState
}

/**
 * Keeps the session: persisted across restarts (no repeated logins), refreshed
 * shortly before it expires, one refresh at a time. Stored in a private
 * SharedPreferences file that is excluded from Android backups and device transfers
 * (res/xml/backup_rules.xml), so tokens never leave the phone.
 */
class AuthManager(context: Context, private val api: SupabaseApi) {
    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private val mutex = Mutex()

    @Volatile
    private var session: Session? = prefs.getString(KEY_SESSION, null)?.let {
        try {
            json.decodeFromString(Session.serializer(), it)
        } catch (_: Exception) {
            null
        }
    }

    private val _state = MutableStateFlow(initialState())
    val state: StateFlow<AuthState> = _state.asStateFlow()

    val isConfigured get() = api.isConfigured

    private fun initialState(): AuthState {
        val s = session ?: return AuthState.SignedOut
        return if (prefs.getBoolean(KEY_EXPIRED, false)) AuthState.Expired(s.userId, s.email) else AuthState.SignedIn(s.userId, s.email)
    }

    val userId: String? get() = (state.value as? AuthState.SignedIn)?.userId

    suspend fun signIn(email: String, password: String): Session {
        val s = api.signIn(email.trim(), password)
        store(s)
        return s
    }

    suspend fun signUp(email: String, password: String): SupabaseApi.SignUpResult {
        val result = api.signUp(email.trim(), password)
        if (result is SupabaseApi.SignUpResult.SignedIn) store(result.session)
        return result
    }

    /** A valid access token, refreshed when needed; null when signed out or expired. */
    suspend fun accessToken(): String? = mutex.withLock {
        val current = session ?: return null
        if (_state.value is AuthState.Expired) return null
        val now = System.currentTimeMillis() / 1000
        if (current.expiresAt - now > 60) return current.accessToken
        try {
            val refreshed = api.refresh(current.refreshToken)
            store(refreshed)
            refreshed.accessToken
        } catch (e: ApiException) {
            if (e.status in 400..499) {
                // The refresh token is no longer valid: ask the user to sign in again.
                prefs.edit().putBoolean(KEY_EXPIRED, true).apply()
                _state.value = AuthState.Expired(current.userId, current.email)
                null
            } else {
                throw e
            }
        }
    }

    /** After the server rejected a token: force a refresh next time. */
    fun invalidateToken() {
        session = session?.copy(expiresAt = 0)
    }

    /** Ends the session on the server (best effort) and forgets it here. */
    suspend fun signOut() {
        val current = session
        try {
            if (current != null && _state.value !is AuthState.Expired) api.signOut(current.accessToken)
        } catch (_: IOException) {
        } catch (_: ApiException) {
        }
        session = null
        prefs.edit().clear().apply()
        _state.value = AuthState.SignedOut
    }

    private fun store(s: Session) {
        session = s
        prefs.edit()
            .putString(KEY_SESSION, json.encodeToString(Session.serializer(), s))
            .putBoolean(KEY_EXPIRED, false)
            .apply()
        _state.value = AuthState.SignedIn(s.userId, s.email)
    }

    companion object {
        const val PREFS = "mink_session"
        private const val KEY_SESSION = "session"
        private const val KEY_EXPIRED = "expired"
    }
}
