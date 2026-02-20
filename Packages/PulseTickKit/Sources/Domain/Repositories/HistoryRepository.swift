//
//  HistoryRepository.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/6/26.
//


public protocol HistoryRepository {
    func loadHistory(symbol: String, interval: TimeInterval, limit: Int) async throws -> [Candle]
}