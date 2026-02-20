//
//  TicksRepository.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


public protocol TicksRepository: Sendable {
    func start() async
    func stop() async
    // Можно сделать AsyncStream<Tick> позже, это будет красиво.
}