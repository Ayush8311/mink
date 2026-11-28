import Foundation

/// Supabase Realtime (Phoenix channels over a WebSocket), used only as a hint: any
/// change to this user's rows triggers a normal pull. Correctness never depends on it.
/// The app runs it only while the panel is visible, like Android runs it only in the
/// foreground, so a hidden MINK keeps no socket and no heartbeat timer.
public actor RealtimeClient {
    let api: SupabaseAPI
    let auth: AuthManager
    let onChange: @Sendable () -> Void
    private var socket: URLSessionWebSocketTask?
    private var loops: [Task<Void, Never>] = []
    private var wanted = false
    private var reconnect: Task<Void, Never>?
    private var backoff: UInt64 = 2
    private var ref = 1
    private let session = URLSession(configuration: .ephemeral)
    static let tables = ["habits", "habit_completions", "task_lists", "tasks", "user_settings"]

    public init(api: SupabaseAPI, auth: AuthManager, onChange: @escaping @Sendable () -> Void) {
        self.api = api; self.auth = auth; self.onChange = onChange
    }

    public func start() {
        wanted = true
        if socket == nil { Task { await connect() } }
    }

    public func stop() {
        wanted = false
        reconnect?.cancel()
        reconnect = nil
        teardown()
    }

    private func teardown() {
        loops.forEach { $0.cancel() }
        loops = []
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
    }

    private func nextRef() -> String { ref += 1; return String(ref) }

    private func connect() async {
        guard wanted, socket == nil, let url = api.realtimeURL else { return }
        guard let token = try? await auth.accessToken(), let userId = await auth.userId, wanted, socket == nil else { return }
        let ws = session.webSocketTask(with: url)
        socket = ws
        ws.resume()
        let changes = Self.tables.map { ["event": "*", "schema": "public", "table": $0, "filter": "user_id=eq.\(userId)"] }
        let join: [String: Any] = [
            "topic": "realtime:mink-\(userId)", "event": "phx_join", "ref": nextRef(),
            "payload": ["config": ["broadcast": ["self": false], "presence": ["key": ""], "postgres_changes": changes], "access_token": token],
        ]
        send(ws, join)
        loops.append(Task { [weak self] in await self?.receive(ws) })
        loops.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard !Task.isCancelled, let self else { return }
                await self.heartbeat(ws)
            }
        })
    }

    private func heartbeat(_ ws: URLSessionWebSocketTask) {
        send(ws, ["topic": "phoenix", "event": "heartbeat", "payload": [String: Any](), "ref": nextRef()])
    }

    private nonisolated func send(_ ws: URLSessionWebSocketTask, _ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let text = String(data: data, encoding: .utf8) else { return }
        ws.send(.string(text)) { _ in }
    }

    private func receive(_ ws: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await ws.receive()
                backoff = 2
                if case .string(let text) = message, text.contains("\"postgres_changes\"") {
                    let event = (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["event"] as? String
                    if event == "postgres_changes" { onChange() }
                }
            } catch {
                await dropped(ws)
                return
            }
        }
    }

    private func dropped(_ ws: URLSessionWebSocketTask) async {
        guard socket === ws else { return }
        teardown()
        guard wanted else { return }
        let delay = backoff
        backoff = min(backoff * 2, 60)
        // A fresh task: the receive loop that noticed the drop was just cancelled.
        reconnect?.cancel()
        reconnect = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.reconnectNow()
        }
    }

    private func reconnectNow() async {
        guard wanted, socket == nil else { return }
        // Changes made while disconnected are recovered by a normal pull.
        onChange()
        await connect()
    }
}
