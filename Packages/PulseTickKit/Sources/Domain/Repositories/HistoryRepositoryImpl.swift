import Foundation

// DTO для свечи (можно вынести отдельно при необходимости)
private struct CandleDTO: Decodable, Sendable {
    let openTime: Int64
    let openPrice: Double
    let highPrice: Double
    let lowPrice: Double
    let closePrice: Double
}

// Имплементация репозитория истории
public final class HistoryRepositoryImpl: HistoryRepository {
    private let baseURL: URL
    private let urlSession: URLSession
    private let tokenProvider: () async throws -> String

    // Внедрение зависимостей через конструктор (baseURL, сессия и способ получить accessToken)
    public init(baseURL: URL, urlSession: URLSession = .shared, tokenProvider: @escaping () async throws -> String) {
        self.baseURL = baseURL
        self.urlSession = urlSession
        self.tokenProvider = tokenProvider
    }

    public func loadHistory(symbol: String, interval: TimeInterval, limit: Int) async throws -> [Candle] {
        let token = try await tokenProvider()
        var url = baseURL
        url.appendPathComponent("history")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "interval", value: String(Int(interval * 1000))),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await urlSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, 200..<300 ~= httpResponse.statusCode else {
            throw URLError(.badServerResponse)
        }
        let dtos = try JSONDecoder().decode([CandleDTO].self, from: data)
        return dtos.map { dto in
            let startDate = Date(timeIntervalSince1970: TimeInterval(dto.openTime) / 1000.0)
            var candle = Candle(start: startDate, price: dto.openPrice)
            candle.high  = dto.highPrice
            candle.low   = dto.lowPrice
            candle.close = dto.closePrice
            return candle
        }
    }
}
