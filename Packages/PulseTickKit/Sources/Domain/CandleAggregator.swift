//
//  CandleTimeframe.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//


import Foundation
import Domain

public enum CandleTimeframe: Sendable {
    case seconds(Int)
    case minutes(Int)

    var interval: TimeInterval {
        switch self {
        case .seconds(let s): return TimeInterval(s)
        case .minutes(let m): return TimeInterval(m * 60)
        }
    }
}

public actor CandleAggregator {
    private let timeframe: CandleTimeframe
    private let maxCandles: Int

    /// Храним свечи по символам
    private var series: [String: [Candle]] = [:]

    public init(timeframe: CandleTimeframe, maxCandles: Int = 200) {
        self.timeframe = timeframe
        self.maxCandles = maxCandles
    }

    public func ingest(_ tick: Tick) -> [Candle] {
        let bucketStart = bucketStartDate(for: tick.time)

        var candles = series[tick.symbol, default: []]

        if let last = candles.last, last.start == bucketStart {
            var updated = last
            updated.high = max(updated.high, tick.price)
            updated.low = min(updated.low, tick.price)
            updated.close = tick.price
            candles[candles.count - 1] = updated
        } else {
            candles.append(Candle(start: bucketStart, price: tick.price))
            if candles.count > maxCandles {
                candles.removeFirst(candles.count - maxCandles)
            }
        }

        series[tick.symbol] = candles
        return candles
    }

    public func getCandles(symbol: String) -> [Candle] {
        series[symbol, default: []]
    }

    private func bucketStartDate(for date: Date) -> Date {
        let interval = timeframe.interval
        let t = date.timeIntervalSince1970
        let bucket = floor(t / interval) * interval
        return Date(timeIntervalSince1970: bucket)
    }
}