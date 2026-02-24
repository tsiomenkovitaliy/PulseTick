//
//  TicksRepository.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//

import Foundation

public protocol TicksRepository: Sendable {
    func start() -> AsyncStream<Tick>
    func stop() async
}