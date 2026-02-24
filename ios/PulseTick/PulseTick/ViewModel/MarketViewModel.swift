import Foundation
import Observation
import Domain
import RealtimeKit
import AuthKit


struct CandleDTO: Decodable {
    let id: Date
    let start: Date
    let open: Double
    let high: Double
    let low: Double
    let close: Double
}

// Маппинг в доменную модель Candle
extension CandleDTO {
    func toDomain(iso: ISO8601DateFormatter) -> Candle {
        return Candle(
            Int64(start.timeIntervalSince1970 * 1000),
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

    /// Доступные пары для переключения в UI.
    /// Сервер уже шлёт тики батчем по этим символам, а мы просто фильтруем по `selectedSymbol`.
    var availableSymbols: [String] = ["EURUSD", "BTCUSD"]

    /// Текущая выбранная пара.
    var selectedSymbol: String = "EURUSD"

    /// Свечи для выбранной пары (данные для графика).
    var candles: [Candle] = []

    /// Диагностика: сколько раз обновлялся UI
    var uiUpdateCount: Int = 0

    /// Диагностика: время последнего UI-апдейта
    @ObservationIgnored private var lastUIUpdateTime: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()

    // данные для ввода пользователем
    var username: String = "emilys"
    var password: String = "emilyspass"

    @ObservationIgnored private let auth: AuthCoordinator
    @ObservationIgnored private let realtime: RealtimeClient
    @ObservationIgnored private let historyRepository: HistoryRepository
    @ObservationIgnored private let ticksRepository: TicksRepository
    @ObservationIgnored private let aggregator = CandleAggregator(timeframe: .seconds(10), maxCandles: 200)
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored private var ticksTask: Task<Void, Never>?

    init(historyRepository: HistoryRepository, auth: AuthCoordinator, realtime: RealtimeClient, ticksRepository: TicksRepository) {
        self.historyRepository = historyRepository
        self.auth = auth
        self.realtime = realtime
        self.ticksRepository = ticksRepository

        self.eventsTask = Task { [weak self] in
            guard let self else { return }
            for await event in self.realtime.events {
                switch event {
                case .state(let s):
                    self.wsState = s.rawValue
                case .log(let text):
                    self.appendLog(text)
                case .message:
                    // Сырые WS-сообщения обрабатываются не в VM, а в репозиториях (TicksRepository).
                    break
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
                
                // Запускаем репозиторий тиков (он сам вызовет realtime.connect())
                ticksTask?.cancel()
                ticksTask = Task { [weak self] in
                    guard let self else { return }
                    for await tick in self.ticksRepository.start() {
                        await self.handleTick(tick)
                    }
                }
            } catch {
                appendLog("Connect WS error: \(error.localizedDescription)")
            }
        }
    }
    
    func loadHistory() async {
        do {
            let history = try await historyRepository.loadHistory(
                symbol: selectedSymbol)
            await aggregator.seed(symbol: selectedSymbol, candles: history)
            await MainActor.run {
                self.candles = history
                self.registerUIUpdate(source: "History")
            }
        } catch {
            await MainActor.run {
                appendLog("History fetch error: \(error.localizedDescription)")
            }
        }
    }

    func disconnectWS() {
        Task {
            await ticksRepository.stop()
            appendLog("WS disconnect")
        }
    }

    /// Переключение пары в UI.
    ///
    /// Важно: WS уже подписан на несколько пар (server отправляет их батчем),
    /// поэтому нам нужно только: подтянуть историю для новой пары и обновить график.
    func selectSymbol(_ symbol: String) {
        guard availableSymbols.contains(symbol) else {
            appendLog("Unknown symbol: \(symbol)")
            return
        }
        guard symbol != selectedSymbol else { return }

        selectedSymbol = symbol
        appendLog("Selected symbol: \(symbol)")

        Task { [weak self] in
            guard let self else { return }
            await self.loadHistory()
        }
    }

    private func handleTick(_ tick: Tick) async {
        let updated = await aggregator.ingest(tick)
        if tick.symbol == selectedSymbol {
            self.candles = updated
            self.registerUIUpdate(source: "Tick")
        }
    }

    /// Продвинутая диагностика UI-апдейтов
    private func registerUIUpdate(source: String) {
        uiUpdateCount += 1

        let now = CFAbsoluteTimeGetCurrent()
        let delta = now - lastUIUpdateTime
        lastUIUpdateTime = now

        let deltaString = String(format: "%.3f", delta)
        print("🔄 UI Update #\(uiUpdateCount) | Δ: \(deltaString)s | Source: \(source) | Candles: \(candles.count)")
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
        ticksTask?.cancel()
        ticksTask = nil
        Task {
            await ticksRepository.stop()
        }
    }
}
