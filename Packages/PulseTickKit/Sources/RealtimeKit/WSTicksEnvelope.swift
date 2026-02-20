//
//  WSTicksEnvelope.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//


import Foundation
import Domain

struct WSTicksEnvelope: Decodable, Sendable {
    let type: String
    let updates: [TickDTO]?
}

struct TickDTO: Decodable, Sendable {
    let symbol: String
    let price: Double
    let ts: Int64 // ms
}

extension TickDTO {
    func toDomain() -> Tick {
        Tick(
            symbol: symbol,
            price: price,
            time: Date(timeIntervalSince1970: TimeInterval(ts) / 1000.0)
        )
    }
}