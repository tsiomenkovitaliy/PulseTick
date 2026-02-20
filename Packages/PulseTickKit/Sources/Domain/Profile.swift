//
//  User 2.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


import Foundation

public struct User: Sendable, Equatable {
    public let id: String
    public let username: String

    public init(id: String, username: String) {
        self.id = id
        self.username = username
    }
}

/// Источник данных: важно для UI (показать “offline” бейдж/состояние)
public enum DataSource: Sendable, Equatable {
    case cache
    case remote
}

/// Результат загрузки: value + откуда пришло
public struct Loaded<Value: Sendable & Equatable>: Sendable, Equatable {
    public let value: Value
    public let source: DataSource

    public init(value: Value, source: DataSource) {
        self.value = value
        self.source = source
    }
}

public protocol ProfileRepository: Sendable {
    /// Offline-first: вернёт кэш сразу (если есть), затем (если возможно) обновит из сети.
    func loadProfile() async throws -> Loaded<User>

    /// Форс-обновление из сети (и сохранение в кэш).
    func refreshProfile() async throws -> User
}