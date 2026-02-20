//
//  Tick 2.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//


import Foundation

public struct Tick: Sendable, Equatable {
    public let symbol: String
    public let price: Double
    public let time: Date

    public init(symbol: String, price: Double, time: Date) {
        self.symbol = symbol
        self.price = price
        self.time = time
    }
}

public struct Candle: Sendable, Equatable, Identifiable {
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

    public var isBull: Bool { close >= open }
    public var bodyLow: Double { min(open, close) }
    public var bodyHigh: Double { max(open, close) }
}