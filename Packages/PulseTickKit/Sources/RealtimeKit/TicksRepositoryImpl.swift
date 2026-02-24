//
//  TicksRepositoryImpl.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//

import Foundation
import Domain
import NetworkKit
import RealtimeKit

/// Репозиторий тиков.
///
/// Важно для строгой Concurrency (Swift 6 checks):
/// - `TicksRepository` часто объявляют как `Sendable`, поэтому имплементация должна быть потокобезопасной.
/// - Чтобы не тащить `@MainActor` (и не получать warning про crossing actor isolation),
///   мы изолируем изменяемое состояние (`eventsTask`) во внутреннем `actor`.
public final class TicksRepositoryImpl: TicksRepository {
    private let realtime: RealtimeClient
    private let symbols: [String]

    private let state = TaskState()

    /// По умолчанию подписываемся на те инструменты, которые используются на главном экране.
    /// Можно передать свои symbols при создании репозитория (например, из Feature/DI).
    public init(realtime: RealtimeClient, symbols: [String] = ["EURUSD", "BTCUSD"]) {
        self.realtime = realtime
        self.symbols = symbols
    }

    public func start() -> AsyncStream<Tick> {
        AsyncStream<Tick> { continuation in
            // Каждое новое start() отменяет предыдущую подписку — иначе будут дубли.
            Task {
                await state.cancelCurrent()
            }

            let task = Task {
                // Подключаемся и подписываемся.
                await realtime.connect(symbols: symbols)

                for await event in realtime.events {
                    if Task.isCancelled { break }

                    switch event {
                    case .message(let text):
                        // DEBUG: выводим сырое сообщение WebSocket
                        print("📡 WS RAW:", text)

                        guard let data = text.data(using: .utf8) else { continue }

                        do {
                            let envelope = try JSONDecoder().decode(WSTicksEnvelope.self, from: data)
                            guard envelope.type == "ticks", let updates = envelope.updates else { continue }

                            for dto in updates {
                                continuation.yield(dto.toDomain())
                            }
                        } catch {
                            // Сервер может слать разные типы событий — ошибки декодирования игнорируем.
                            continue
                        }

                    case .state, .log:
                        // Состояние/логи можно пробрасывать отдельным стримом, если потребуется.
                        break
                    }
                }

                continuation.finish()
            }

            Task {
                await state.setCurrent(task)
            }
        }
    }

    public func stop() async {
        await state.cancelCurrent()
        await realtime.disconnect()
    }
}

// MARK: - Internal state

private actor TaskState {
    private var current: Task<Void, Never>?

    func setCurrent(_ task: Task<Void, Never>) {
        current = task
    }

    func cancelCurrent() {
        current?.cancel()
        current = nil
    }
}
