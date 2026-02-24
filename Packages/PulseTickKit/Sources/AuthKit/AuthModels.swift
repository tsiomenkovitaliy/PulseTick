import Foundation

/// Публичная модель пользователя, которую видит приложение.
public struct AuthUser: Sendable, Equatable {
    public let id: String
    public let username: String

    public init(id: String, username: String) {
        self.id = id
        self.username = username
    }
}

/// DTO, которое декодируется из ответов auth-сервиса.
/// Держим его отдельно от публичной модели на случай,
/// если протокол API поменяется.
struct AuthUserDTO: Decodable, Sendable, Equatable {
    let id: String
    let username: String

    func toPublic() -> AuthUser {
        AuthUser(id: id, username: username)
    }
}

