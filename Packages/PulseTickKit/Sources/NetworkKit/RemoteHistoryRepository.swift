final class RemoteHistoryRepository: HistoryRepository {
    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    func loadHistory(symbol: String) async throws -> [Candle] {
        struct Response: Decodable {
            let points: [Candle]
        }
        let response: Response = try await api.request(
            "/history",
            method: .get,
            parameters: ["symbol": symbol],
            encoding: nil,
            requiresAuth: true
        )
        return response.points
    }
}