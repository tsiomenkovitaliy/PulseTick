//
//  Candle.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//


import Foundation

public struct Candle: Decodable, Sendable, Equatable, Identifiable {
    public let id: Date          // старт бакета = уникальный id
    public let start: Date
    public var open: Double
    public var high: Double
    public var low: Double
    public var close: Double

    public init(start: Date, price: Double) {
        self.id = start
        self.start = start
        self.open = price
        self.high = price
        self.low = price
        self.close = price
    }

    // Full OHLC initializer with Date
    public init(start: Date, open: Double, high: Double, low: Double, close: Double) {
        self.id = start
        self.start = start
        self.open = open
        self.high = high
        self.low = low
        self.close = close
    }

    // Convenience initializer from milliseconds since epoch and OHLC
    public init(_ openTimeMillis: Int64, _ open: Double, _ high: Double, _ low: Double, _ close: Double) {
        let date = Date(timeIntervalSince1970: TimeInterval(openTimeMillis) / 1000.0)
        self.id = date
        self.start = date
        self.open = open
        self.high = high
        self.low = low
        self.close = close
    }

    public var isBull: Bool { close >= open }
    public var bodyLow: Double { min(open, close) }
    public var bodyHigh: Double { max(open, close) }
}

