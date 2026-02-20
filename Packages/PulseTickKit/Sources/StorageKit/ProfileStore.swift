//
//  ProfileStore.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


import Foundation
import Domain

public protocol ProfileStore: Sendable {
    func read() async -> User?
    func write(_ user: User) async
}

public actor InMemoryProfileStore: ProfileStore {
    private var user: User?

    public init() {}

    public func read() async -> User? { user }
    public func write(_ user: User) async { self.user = user }
}