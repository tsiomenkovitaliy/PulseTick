//
//  NetworkClient.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


import Foundation
import AuthKit

public struct NetworkClient: Sendable {
    public enum NetworkError: Error, Sendable {
        case invalidResponse
        case unauthorized
    }

    private let auth: AuthCoordinator

    public init(auth: AuthCoordinator) {
        self.auth = auth
    }

    /// Универсальный запрос с автоматическим refresh+retry на 401.
    public func perform(_ makeRequest: @Sendable (String) throws -> URLRequest) async throws -> (Data, HTTPURLResponse) {
        // 1) Первый заход с текущим/валидным токеном
        do {
            let token = try await auth.validAccessToken()
            let req = try makeRequest(token)
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw NetworkError.invalidResponse }

            if http.statusCode == 401 {
                throw NetworkError.unauthorized
            }
            return (data, http)
        } catch NetworkError.unauthorized {
            // 2) При 401 форсим получение нового токена (AuthCoordinator сам сделает один refresh на всех)
            let token = try await auth.validAccessToken() // здесь уже будет refresh, если нужен
            let req = try makeRequest(token)
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw NetworkError.invalidResponse }
            if http.statusCode == 401 { throw NetworkError.unauthorized }
            return (data, http)
        }
    }
}