import Foundation
import Observation
import Domain
import RealtimeKit
import AuthKit

struct CandleDTO: Decodable {
    let id: String      // "2026-01-06T18:03:00.000Z"
    let start: String   // "2026-01-06T18:03:00.000Z"
    let open: Double
    let high: Double
    let low: Double
    let close: Double
}

// Маппинг в доменную модель Candle
extension CandleDTO {
    func toDomain(iso: ISO8601DateFormatter) -> Candle? {
        guard let startDate = iso.date(from: start) ?? iso.date(from: id) else { return nil }
        return Candle(
            Int64(startDate.timeIntervalSince1970 * 1000),
            open,
            high,
            low,
            close
        )
    }
}

@MainActor
@Observable
final class MarketViewModel {
    var log: [String] = []
    var wsState: String = RealtimeClient.State.disconnected.rawValue
    var userName: String = "-"

    var selectedSymbol: String = "EURUSD"
    var candles: [Candle] = []

    // данные для ввода пользователем
    var username: String = "emilys"
    var password: String = "emilyspass"

    @ObservationIgnored private let auth: AuthCoordinator
    @ObservationIgnored private let realtime: RealtimeClient
    @ObservationIgnored private let historyRepository: HistoryRepository
    @ObservationIgnored private let aggregator = CandleAggregator(timeframe: .seconds(10), maxCandles: 200)
    @ObservationIgnored private var eventsTask: Task<Void, Never>?

    init(historyRepository: HistoryRepository, auth: AuthCoordinator, realtime: RealtimeClient) {
        self.historyRepository = historyRepository
        self.auth = auth
        self.realtime = realtime

        self.eventsTask = Task { [weak self] in
            guard let self else { return }
            for await event in self.realtime.events {
                switch event {
                case .state(let s):
                    self.wsState = s.rawValue
                case .log(let text):
                    self.appendLog(text)
                case .ticks(let text):
                    await self.handleTicks(text)
                }
            }
        }
    }

    // логин по введённым username/password
    func login() {
        Task {
            do {
                appendLog("Login…")
                let user = try await auth.login(username: username, password: password)
                userName = user.username
                appendLog("Logged in as: \(user.username)")
            } catch {
                appendLog("Login error: \(error.localizedDescription)")
            }
        }
    }

    // подключение WS: если нет токена, сначала логин
    func connectWS() {
        Task {
            do {
                if await auth.getTokens() == nil {
                    appendLog("No tokens. Logging in before WS…")
                    let user = try await auth.login(username: username, password: password)
                    userName = user.username
                    appendLog("Logged in as: \(user.username)")
                }
                
                // сразу подтянуть историю:
                await loadHistory()
                appendLog("WS connect…")
                realtime.connect()
            } catch {
                appendLog("Connect WS error: \(error.localizedDescription)")
            }
        }
    }
    
    func loadHistory() async {
        do {
            let history = try await historyRepository.loadHistory(
                symbol: selectedSymbol)
            await MainActor.run {
                self.candles = history
            }
        } catch {
            await MainActor.run {
                appendLog("History fetch error: \(error.localizedDescription)")
            }
        }
    }

    func disconnectWS() {
        realtime.disconnect()
        appendLog("WS disconnect")
    }

    private func handleTicks(_ text: String) async {
        guard let data = text.data(using: .utf8) else { return }
        do {
            let msg = try JSONDecoder().decode(WSTicksEnvelope.self, from: data)
            guard msg.type == "ticks", let updates = msg.updates else { return }
            for dto in updates {
                let tick = dto.toDomain()
                let updated = await aggregator.ingest(tick)
                if tick.symbol == selectedSymbol {
                    self.candles = updated
                }
            }
        } catch {
            appendLog("decode ticks error: \(error.localizedDescription)")
        }
    }

    private func appendLog(_ text: String) {
        print(text)
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        log.append("[\(ts)] \(text)")
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }

    // вызывайте при уходе с экрана/фон
    func shutdown() {
        eventsTask?.cancel()
        eventsTask = nil
        realtime.disconnect()
    }
}

