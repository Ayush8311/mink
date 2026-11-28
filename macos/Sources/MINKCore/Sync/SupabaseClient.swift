import Foundation

/// A signed-in Supabase session. Stored only in the login Keychain.
public struct Session: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    /// Epoch seconds.
    public var expiresAt: Int64
    public var userId: String
    public var email: String

    public init(accessToken: String, refreshToken: String, expiresAt: Int64, userId: String, email: String) {
        self.accessToken = accessToken; self.refreshToken = refreshToken; self.expiresAt = expiresAt; self.userId = userId; self.email = email
    }
}

/// The server answered with an error (as opposed to the network failing).
public struct APIError: Error, Sendable, CustomStringConvertible {
    public let status: Int
    public let code: String?
    public let message: String
    public var isAuthError: Bool { status == 401 || code == "PGRST301" || code == "PGRST303" }
    public var description: String { message }
    public init(status: Int, code: String?, message: String) { self.status = status; self.code = code; self.message = message }
}

public enum SignUpResult: Sendable, Equatable {
    case signedIn(Session)
    /// Email confirmation is on for the project: the user must click the emailed link first.
    case confirmEmail(String)
}

/// What sync needs from Supabase. The real client and the test fake both implement it.
public protocol SupabaseAPI: Sendable {
    var isConfigured: Bool { get }
    var realtimeURL: URL? { get }
    func signIn(email: String, password: String) async throws -> Session
    func signUp(email: String, password: String) async throws -> SignUpResult
    func refresh(_ refreshToken: String) async throws -> Session
    func signOut(_ accessToken: String) async throws
    /// Insert-or-update by primary key. Idempotent: retrying a push never duplicates.
    func upsert(_ table: String, onConflict: String, body: Data, token: String) async throws
    /// Rows changed at or after `since` (all rows when nil), oldest first, as a JSON array.
    func changedSince(_ table: String, since: String?, offset: Int, limit: Int, token: String) async throws -> Data
    func hasAnyRow(_ table: String, token: String) async throws -> Bool
}

/// A deliberately small Supabase client, like Android's `SupabaseApi.kt`: email/password
/// auth (GoTrue), PostgREST reads and upserts. Only the project URL and the publishable
/// key are known to the app; every data request carries the user's access token, so
/// Row Level Security decides what it may read and write.
public final class SupabaseClient: SupabaseAPI {
    let baseURL: String
    let key: String
    let session: URLSession

    public init(url: String, publishableKey: String) {
        baseURL = url.hasSuffix("/") ? String(url.dropLast()) : url
        key = publishableKey
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["apikey": publishableKey, "X-Client-Info": "mink-macos/1.0"]
        session = URLSession(configuration: config)
    }

    public var isConfigured: Bool { baseURL.hasPrefix("https://") && !key.isEmpty }

    public var realtimeURL: URL? {
        guard isConfigured, var c = URLComponents(string: baseURL.replacingOccurrences(of: "https://", with: "wss://") + "/realtime/v1/websocket") else { return nil }
        c.queryItems = [URLQueryItem(name: "apikey", value: key), URLQueryItem(name: "vsn", value: "1.0.0")]
        return c.url
    }

    // MARK: Auth

    public func signUp(email: String, password: String) async throws -> SignUpResult {
        let obj = try await json(auth("/auth/v1/signup", ["email": email, "password": password]))
        if obj["access_token"] != nil { return .signedIn(try parseSession(obj)) }
        return .confirmEmail(email)
    }

    public func signIn(email: String, password: String) async throws -> Session {
        try parseSession(try await json(auth("/auth/v1/token?grant_type=password", ["email": email, "password": password])))
    }

    public func refresh(_ refreshToken: String) async throws -> Session {
        try parseSession(try await json(auth("/auth/v1/token?grant_type=refresh_token", ["refresh_token": refreshToken])))
    }

    public func signOut(_ accessToken: String) async throws {
        var r = URLRequest(url: URL(string: baseURL + "/auth/v1/logout?scope=local")!)
        r.httpMethod = "POST"
        r.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        _ = try await call(r)
    }

    private func auth(_ path: String, _ body: [String: String]) throws -> URLRequest {
        var r = URLRequest(url: URL(string: baseURL + path)!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }

    private func json(_ r: URLRequest) async throws -> [String: Any] {
        (try JSONSerialization.jsonObject(with: try await call(r)) as? [String: Any]) ?? [:]
    }

    private func parseSession(_ o: [String: Any]) throws -> Session {
        guard let user = o["user"] as? [String: Any] else { throw APIError(status: 500, code: nil, message: "No user in the server's answer") }
        guard let access = o["access_token"] as? String, let refresh = o["refresh_token"] as? String, let id = user["id"] as? String else {
            throw APIError(status: 500, code: nil, message: "Incomplete session from the server")
        }
        let expiresIn = (o["expires_in"] as? NSNumber)?.int64Value ?? 3600
        let expiresAt = (o["expires_at"] as? NSNumber)?.int64Value ?? Int64(Date().timeIntervalSince1970) + expiresIn
        return Session(accessToken: access, refreshToken: refresh, expiresAt: expiresAt, userId: id, email: user["email"] as? String ?? "")
    }

    // MARK: Data

    public func upsert(_ table: String, onConflict: String, body: Data, token: String) async throws {
        var c = URLComponents(string: "\(baseURL)/rest/v1/\(table)")!
        c.queryItems = [URLQueryItem(name: "on_conflict", value: onConflict)]
        var r = URLRequest(url: c.url!)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        r.httpBody = body
        _ = try await call(r)
    }

    public func changedSince(_ table: String, since: String?, offset: Int, limit: Int, token: String) async throws -> Data {
        var c = URLComponents(string: "\(baseURL)/rest/v1/\(table)")!
        var q = [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: "server_updated_at.asc"),
                 URLQueryItem(name: "offset", value: String(offset)), URLQueryItem(name: "limit", value: String(limit))]
        if let since { q.append(URLQueryItem(name: "server_updated_at", value: "gte.\(since)")) }
        c.queryItems = q
        var r = URLRequest(url: c.url!)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await call(r)
    }

    public func hasAnyRow(_ table: String, token: String) async throws -> Bool {
        var c = URLComponents(string: "\(baseURL)/rest/v1/\(table)")!
        c.queryItems = [URLQueryItem(name: "select", value: "user_id"), URLQueryItem(name: "deleted", value: "eq.false"), URLQueryItem(name: "limit", value: "1")]
        var r = URLRequest(url: c.url!)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data = try await call(r)
        return !((try JSONSerialization.jsonObject(with: data) as? [Any]) ?? []).isEmpty
    }

    // MARK: Transport

    private func call(_ r: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let code = (o?["code"] as? String) ?? (o?["error_code"] as? String) ?? (o?["error"] as? String)
            let message = (o?["msg"] as? String) ?? (o?["message"] as? String) ?? (o?["error_description"] as? String) ?? "Request failed (\(status))"
            throw APIError(status: status, code: code, message: message)
        }
        return data
    }
}

/// Where the session is kept between launches (Keychain in the app, memory in tests).
public protocol SessionStore: Sendable {
    func load() -> (session: Session, expired: Bool)?
    func save(_ session: Session, expired: Bool)
    func clear()
}

public enum AuthState: Sendable, Equatable {
    case signedOut
    case signedIn(userId: String, email: String)
    /// The session can no longer be refreshed (e.g. password changed elsewhere). Data stays.
    case expired(userId: String, email: String)
}

/// Keeps the session: persisted across launches, refreshed shortly before it expires,
/// one refresh at a time (the actor serialises them). Port of Android's `AuthManager`.
public actor AuthManager {
    let api: SupabaseAPI
    let store: SessionStore
    private var session: Session?
    private var expired = false
    private var refreshing: Task<Session, Error>?
    private var onState: (@Sendable (AuthState) -> Void)?

    public init(api: SupabaseAPI, store: SessionStore) {
        self.api = api
        self.store = store
        if let s = store.load() { session = s.session; expired = s.expired }
    }

    public func setOnState(_ f: @escaping @Sendable (AuthState) -> Void) { onState = f; f(state) }

    public var state: AuthState {
        guard let s = session else { return .signedOut }
        return expired ? .expired(userId: s.userId, email: s.email) : .signedIn(userId: s.userId, email: s.email)
    }

    public var userId: String? { if case .signedIn(let id, _) = state { return id }; return nil }

    public func signIn(email: String, password: String) async throws {
        let s = try await api.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
        save(s)
    }

    public func signUp(email: String, password: String) async throws -> SignUpResult {
        let r = try await api.signUp(email: email.trimmingCharacters(in: .whitespaces), password: password)
        if case .signedIn(let s) = r { save(s) }
        return r
    }

    /// A valid access token, refreshed when needed; nil when signed out or expired.
    public func accessToken() async throws -> String? {
        guard let current = session, !expired else { return nil }
        let now = Int64(Date().timeIntervalSince1970)
        if current.expiresAt - now > 60 { return current.accessToken }
        // One refresh at a time: concurrent callers wait for the same request.
        let task = refreshing ?? Task { [api] in try await api.refresh(current.refreshToken) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let refreshed = try await task.value
            if session?.userId == refreshed.userId { save(refreshed) }
            return refreshed.accessToken
        } catch let e as APIError where (400..<500).contains(e.status) {
            // The refresh token is no longer valid: ask the user to sign in again.
            expired = true
            store.save(current, expired: true)
            onState?(state)
            return nil
        }
    }

    /// After the server rejected a token: force a refresh next time.
    public func invalidateToken() { session?.expiresAt = 0 }

    /// Ends the session on the server (best effort) and forgets it here.
    public func signOut() async {
        if let s = session, !expired { try? await api.signOut(s.accessToken) }
        session = nil
        expired = false
        store.clear()
        onState?(state)
    }

    private func save(_ s: Session) {
        session = s
        expired = false
        store.save(s, expired: false)
        onState?(state)
    }
}
