import AuthKit
import Foundation

@MainActor
public final class RealtimeClient {

    public enum State: String, Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case reconnecting
    }

    public enum Event: Sendable, Equatable {
        case state(State)
        case log(String)
        case ticks(String)
    }

    public let events: AsyncStream<Event>

    private let auth: AuthCoordinator
    private let url: URL

    private var continuation: AsyncStream<Event>.Continuation?

    private var wsTask: URLSessionWebSocketTask?
    private var connectTask: Task<Void, Never>?
    private var receiveTask: Task<Void, Never>?

    private var reconnectAttempt: Int = 0

    private var state: State = .disconnected {
        didSet { emit(.state(state)) }
    }

    public init(auth: AuthCoordinator, url: URL) {
        self.auth = auth
        self.url = url

        var tmp: AsyncStream<Event>.Continuation?
        self.events = AsyncStream<Event> { cont in
            tmp = cont
        }
        self.continuation = tmp
    }

    public func connect() {
        guard state == .disconnected else { return }
        state = .connecting

        connectTask?.cancel()
        connectTask = Task { [weak self] in
            guard let self else { return }
            await self.connectInternal()
        }
    }

    public func disconnect() {
        state = .disconnected

        connectTask?.cancel()
        connectTask = nil

        receiveTask?.cancel()
        receiveTask = nil

        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil

        emit(.log("WS: disconnected"))
    }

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

            try await send(json: ["type": "subscribe", "symbols": ["EURUSD", "BTCUSD"]])

            receiveTask?.cancel()
            receiveTask = Task { [weak self] in
                guard let self else { return }
                await self.receiveLoop()
            }
        } catch {
            emit(.log("WS connect error: \(error.localizedDescription)"))
            scheduleReconnect()
        }
    }

    private func receiveLoop() async {
        guard let task = wsTask else { return }

        do {
            while !Task.isCancelled {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    emit(.ticks(text))
                case .data(let data):
                    emit(.ticks(String(data: data, encoding: .utf8) ?? "<binary>"))
                @unknown default:
                    emit(.ticks("<unknown message>"))
                }
            }
        } catch {
            if Task.isCancelled { return }
            emit(.log("WS receive error: \(error.localizedDescription)"))
            scheduleReconnect()
        }
    }

    private func send(json: [String: Any]) async throws {
        guard let task = wsTask else { return }
        let data = try JSONSerialization.data(withJSONObject: json)
        let text = String(decoding: data, as: UTF8.self)
        try await task.send(.string(text))
    }

    private func scheduleReconnect() {
        guard state != .disconnected else { return }

        state = .reconnecting

        receiveTask?.cancel()
        receiveTask = nil

        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil

        reconnectAttempt += 1
        let delay = min(Double(reconnectAttempt) * 1.5, 8.0)
        emit(.log("WS: reconnect in \(String(format: "%.1f", delay))s (attempt \(reconnectAttempt))"))

        Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            self.state = .disconnected
            self.connect()
        }
    }

    private func emit(_ event: Event) {
        continuation?.yield(event)
    }

    deinit {
        continuation?.finish()
    }
}
