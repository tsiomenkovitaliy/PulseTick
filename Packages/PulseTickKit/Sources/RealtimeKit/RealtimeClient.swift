import AuthKit
import Foundation

/// Инфраструктурный клиент real-time канала.
///
/// Важно:
/// - Это `actor`, чтобы все состояние (wsTask/подписки/reconnect) было потокобезопасным.
/// - `events` помечен как `nonisolated`, чтобы потребителю не нужно было `await` для чтения стрима.
/// - UI/VM не должны знать про JSON/транспорт — на следующем шаге вынесем decoding из VM в репозиторий.
public actor RealtimeClient {

    // MARK: - Types

    public enum State: String, Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case reconnecting
    }

    public enum Event: Sendable, Equatable {
        case state(State)
        case log(String)
        /// Сырой текст WS сообщения. Декодинг должен происходить выше (Repository/Mapper).
        case message(String)
    }

    public struct Subscription: Sendable, Equatable {
        public let symbols: [String]

        public init(symbols: [String]) {
            self.symbols = symbols
        }
    }

    // MARK: - Public API

    /// Поток событий. `nonisolated` — можно слушать без `await`.
    public nonisolated let events: AsyncStream<Event>

    // MARK: - Dependencies

    private let auth: AuthCoordinator
    private let url: URL

    // MARK: - State

    private let continuation: AsyncStream<Event>.Continuation

    private var wsTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?

    private var reconnectAttempt: Int = 0
    private var subscription: Subscription?

    private var state: State = .disconnected {
        didSet { emit(.state(state)) }
    }

    // MARK: - Init

    public init(auth: AuthCoordinator, url: URL) {
        self.auth = auth
        self.url = url

        var tmp: AsyncStream<Event>.Continuation!
        self.events = AsyncStream<Event> { cont in
            tmp = cont
        }
        self.continuation = tmp

        // Первичное состояние — полезно для UI, если он подписался заранее.
        continuation.yield(.state(.disconnected))
    }

    deinit {
        continuation.finish()
    }

    // MARK: - Lifecycle

    /// Подключиться и подписаться на набор инструментов.
    ///
    /// Повторный вызов с теми же symbols безопасен.
    public func connect(symbols: [String]) {
        subscription = Subscription(symbols: symbols)

        // Если уже подключены — просто (пере)подпишемся.
        if state == .connected {
            Task { [symbols] in
                try? await self.sendSubscribe(symbols: symbols)
            }
            return
        }

        guard state == .disconnected else {
            return
        }

        state = .connecting

        // Если ранее был запланирован reconnect — отменяем.
        reconnectTask?.cancel()
        reconnectTask = nil

        Task {
            await connectInternal()
        }
    }

    /// Полностью отключиться и прекратить любые reconnect попытки.
    public func disconnect() {
        state = .disconnected

        reconnectTask?.cancel()
        reconnectTask = nil

        cleanupConnection()

        emit(.log("WS: disconnected"))
    }

    // MARK: - Internals

    private func connectInternal() async {
        do {
            let access = try await auth.validAccessToken()

            var request = URLRequest(url: url)
            request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")

            let task = URLSession.shared.webSocketTask(with: request)
            wsTask = task
            task.resume()

            reconnectAttempt = 0
            state = .connected
            emit(.log("WS: connected"))

            if let sub = subscription {
                try await sendSubscribe(symbols: sub.symbols)
            }

            // Стартуем receive loop
            receiveTask?.cancel()
            receiveTask = Task { [weak task] in
                // task захватываем слабой ссылкой, чтобы не удерживать его после cleanup
                await self.receiveLoop(task: task)
            }
        } catch {
            emit(.log("WS connect error: \(error.localizedDescription)"))
            scheduleReconnect(reason: "connect error")
        }
    }

    private func receiveLoop(task: URLSessionWebSocketTask?) async {
        guard let task else { return }

        do {
            while !Task.isCancelled {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    emit(.message(text))
                case .data(let data):
                    emit(.message(String(data: data, encoding: .utf8) ?? "<binary>"))
                @unknown default:
                    emit(.message("<unknown message>"))
                }
            }
        } catch {
            if Task.isCancelled { return }
            emit(.log("WS receive error: \(error.localizedDescription)"))
            scheduleReconnect(reason: "receive error")
        }
    }

    private func sendSubscribe(symbols: [String]) async throws {
        try await send(json: [
            "type": "subscribe",
            "symbols": symbols
        ])
    }

    private func send(json: [String: Any]) async throws {
        guard let task = wsTask else { return }
        let data = try JSONSerialization.data(withJSONObject: json)
        let text = String(decoding: data, as: UTF8.self)
        try await task.send(.string(text))
    }

    private func scheduleReconnect(reason: String) {
        guard state != .disconnected else { return }

        state = .reconnecting

        cleanupConnection()

        reconnectAttempt += 1

        // Экспоненциальный backoff с капом и небольшим jitter.
        let base: Double = 0.6
        let cap: Double = 8.0
        let exp = min(pow(2.0, Double(reconnectAttempt - 1)) * base, cap)
        let jitter = Double.random(in: 0.0...0.25)
        let delay = min(exp + jitter, cap)

        emit(.log("WS: reconnect in \(String(format: "%.2f", delay))s (attempt \(reconnectAttempt), \(reason))"))

        reconnectTask?.cancel()
        reconnectTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }

            // Снова пробуем подключиться с последней подпиской.
            // Если подписки нет — просто подключимся без subscribe (или можно не коннектиться вовсе).
            if let sub = subscription {
                self.state = .disconnected
                self.connect(symbols: sub.symbols)
            } else {
                self.state = .disconnected
                self.connect(symbols: [])
            }
        }
    }

    private func cleanupConnection() {
        receiveTask?.cancel()
        receiveTask = nil

        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
    }

    private func emit(_ event: Event) {
        continuation.yield(event)
    }
}
