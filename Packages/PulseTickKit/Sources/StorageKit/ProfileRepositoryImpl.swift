//
//  ProfileRepositoryImpl.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


import Foundation
import Domain
import NetworkKit

public final class ProfileRepositoryImpl: ProfileRepository {
    private let store: ProfileStore
    private let api: ProfileAPI

    public init(store: ProfileStore, api: ProfileAPI) {
        self.store = store
        self.api = api
    }

    public func loadProfile() async throws -> Loaded<User> {
        // 1) Сначала кэш
        if let cached = await store.read() {
            // В реальном UI: показываем кэш мгновенно
            // Параллельно можно сделать "тихое" обновление — но тогда нужен стрим/observer.
            return Loaded(value: cached, source: .cache)
        }

        // 2) Если кэша нет — идём в сеть
        let remote = try await api.fetchMe()
        await store.write(remote)
        return Loaded(value: remote, source: .remote)
    }

    public func refreshProfile() async throws -> User {
        let remote = try await api.fetchMe()
        await store.write(remote)
        return remote
    }
}