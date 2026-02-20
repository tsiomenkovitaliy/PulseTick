//
//  HistoryRepository.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/6/26.
//

import Foundation

public protocol HistoryRepository {
    func loadHistory(symbol: String) async throws -> [Candle]
}
