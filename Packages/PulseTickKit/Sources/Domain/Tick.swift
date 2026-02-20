//
//  Tick.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


public struct Tick: Sendable, Equatable {
    public let symbol: String
    public let price: Double
    public let timestamp: Date

    public init(symbol: String, price: Double, timestamp: Date) {
        self.symbol = symbol
        self.price = price
        self.timestamp = timestamp
    }
}