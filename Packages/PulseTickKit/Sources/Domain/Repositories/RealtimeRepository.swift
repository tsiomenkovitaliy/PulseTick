//
//  RealtimeRepository.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/6/26.
//


public protocol RealtimeRepository {
    func start(symbols: [String]) -> AsyncStream<Candle>
    func stop()
}