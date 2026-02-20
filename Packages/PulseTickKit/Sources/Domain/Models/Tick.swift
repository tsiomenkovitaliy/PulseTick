//
//  Tick.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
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
