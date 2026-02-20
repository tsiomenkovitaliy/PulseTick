public protocol HistoryRepository {
    func loadHistory(symbol: String, interval: TimeInterval, limit: Int) async throws -> [Candle]
}