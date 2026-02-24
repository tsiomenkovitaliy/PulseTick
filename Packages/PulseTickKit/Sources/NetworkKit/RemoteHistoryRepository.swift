//
//  RemoteHistoryRepository.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/6/26.
//
import Domain
import Foundation

public final class RemoteHistoryRepository: HistoryRepository {
    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public func loadHistory(symbol: String) async throws -> [Candle] {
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
