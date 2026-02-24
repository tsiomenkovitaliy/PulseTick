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

    /// Засеиваем агрегатор историей.
    /// Нужно вызывать после загрузки /history, иначе первый тик перезатрёт `candles` только «свежими» свечами.
    ///
    /// - Important: candles должны быть уже в нужном timeframe (например 1m) и отсортированы по start.
    public func seed(symbol: String, candles: [Candle]) {
        guard !candles.isEmpty else {
            series[symbol] = []
            return
        }

        // На всякий случай сортируем и убираем дубликаты по start.
        let sorted = candles.sorted { $0.start < $1.start }
        var dedup: [Candle] = []
        dedup.reserveCapacity(sorted.count)

        var lastStart: Date?
        for c in sorted {
            if lastStart == c.start {
                // Если дубликаты — оставляем более «свежую» (последнюю) версию.
                dedup[dedup.count - 1] = c
            } else {
                dedup.append(c)
                lastStart = c.start
            }
        }

        // Обрезаем по maxCandles (как и в ingest)
        if dedup.count > maxCandles {
            series[symbol] = Array(dedup.suffix(maxCandles))
        } else {
            series[symbol] = dedup
        }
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
