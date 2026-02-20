//
//  ProfileAPI.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


import Foundation
import Domain
import AuthKit

public protocol ProfileAPI: Sendable {
    func fetchMe() async throws -> User
}

/// Реальная реализация поверх URLSession (можно потом заменить на Alamofire)
public struct HTTPProfileAPI: ProfileAPI {
    private let baseURL: URL
    private let auth: AuthCoordinator

    public init(baseURL: URL, auth: AuthCoordinator) {
        self.baseURL = baseURL
        self.auth = auth
    }

    public func fetchMe() async throws -> User {
        let token = try await auth.validAccessToken()
        let url = baseURL.appendingPathComponent("/auth/me")

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            // 401 будет обработан на уровне AuthCoordinator/NetworkClient (см. ниже),
            // но здесь оставляем простую ошибку.
            throw URLError(.userAuthenticationRequired)
        }

        struct DTO: Decodable, Sendable { let id: String; let username: String }
        let dto = try JSONDecoder().decode(DTO.self, from: data)
        return User(id: dto.id, username: dto.username)
    }
}