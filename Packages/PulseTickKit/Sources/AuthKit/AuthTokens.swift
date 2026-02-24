import Foundation

/// Универсальная модель токенов авторизации,
/// совместимая с Keychain (Codable) и безопасная для concurrency (Sendable).
public struct AuthTokens: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Date

    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// Обновляем заранее, чтобы избежать гонок на границе истечения
    public var isExpiredSoon: Bool {
        Date() >= expiresAt.addingTimeInterval(-5)
    }
}

