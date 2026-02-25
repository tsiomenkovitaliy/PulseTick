//
//  WSTicksEnvelope.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//


import Foundation
import Domain

public struct WSTicksEnvelope: Decodable, Sendable {
    public let type: String
    public let updates: [TickDTO]?
}

public struct TickDTO: Decodable, Sendable {
    let symbol: String
    let price: Double
    let ts: Int64 // ms
    let open: Double?
    let high: Double?
    let low: Double?
    let close: Double?
}

extension TickDTO {
    public func toDomain() -> Tick {
        Tick(
            symbol: symbol,
            price: price,
            time: Date(timeIntervalSince1970: TimeInterval(ts) / 1000.0)
        )
    }
}
