import Foundation

/// Координатор авторизации.
/// Задача:
/// 1) Хранить токены
/// 2) Отдавать валидный access token
/// 3) Гарантировать, что refresh выполняется ОДИН раз при параллельных запросах (coalescing)
public actor AuthCoordinator {

    // MARK: - Errors

    public enum AuthError: Swift.Error, LocalizedError, Sendable {
        case notLoggedIn
        case unauthorized
        case badResponse
        case encodingFailed
        case decodingFailed

        public var errorDescription: String? {
            switch self {
            case .notLoggedIn: return "Пользователь не залогинен"
            case .unauthorized: return "Не авторизован"
            case .badResponse: return "Некорректный ответ сервера"
            case .encodingFailed: return "Ошибка кодирования запроса"
            case .decodingFailed: return "Ошибка декодирования ответа"
            }
        }
    }

    // MARK: - Public Models

    public struct UserDTO: Decodable, Sendable, Equatable {
        public let id: String
        public let username: String
    }

    public typealias Tokens = AuthTokens

    // MARK: - Private DTO

    private struct LoginRequest: Encodable, Sendable {
        let username: String
        let password: String
    }

    private struct LoginResponse: Decodable, Sendable {
        let accessToken: String
        let refreshToken: String
        let expiresInSeconds: Int
        let user: UserDTO
    }

    private struct RefreshRequest: Encodable, Sendable {
        let refreshToken: String
    }

    private struct RefreshResponse: Decodable, Sendable {
        let accessToken: String
        let refreshToken: String
        let expiresInSeconds: Int
    }

    // MARK: - State

    private let baseURL: URL
    private let tokenStore: TokenStore
    private var tokens: Tokens?

    /// Если refresh уже идёт — все ожидают один и тот же Task
    private var refreshTask: Task<Tokens, Swift.Error>?

    /// Для диагностики/тестов: сколько раз реально запускали refresh
    private var refreshCount: Int = 0

    // MARK: - Helpers

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        return d
    }()

    // MARK: - Init

    public init(baseURL: URL, tokenStore: TokenStore) {
        self.baseURL = baseURL
        self.tokenStore = tokenStore
        self.tokens = tokenStore.read()
    }

    // MARK: - Public API

    public func getTokens() -> Tokens? {
        tokens
    }

    public func getRefreshCount() -> Int {
        refreshCount
    }

    /// Логин. Сохраняет токены. Возвращает пользователя.
    @discardableResult
    public func login(username: String, password: String) async throws -> UserDTO {
        let url = baseURL.appendingPathComponent("/auth/login")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        do {
            req.httpBody = try Self.encoder.encode(LoginRequest(username: username, password: password))
        } catch {
            throw AuthError.encodingFailed
        }

        let (data, response) = try await URLSession.shared.data(for: req)
        let http = try requireHTTP(response)

        guard (200..<300).contains(http.statusCode) else {
            throw http.statusCode == 401 ? AuthError.unauthorized : AuthError.badResponse
        }

        let dto: LoginResponse
        do {
            dto = try Self.decoder.decode(LoginResponse.self, from: data)
        } catch {
            throw AuthError.decodingFailed
        }

        let newTokens = Tokens(
            accessToken: dto.accessToken,
            refreshToken: dto.refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(dto.expiresInSeconds))
        )

        self.tokens = newTokens
        try? tokenStore.save(newTokens)
        return dto.user
    }

    /// Разлогин (очистка токенов).
    public func logout() {
        tokens = nil
        refreshTask?.cancel()
        refreshTask = nil
        try? tokenStore.clear()
    }

    /// Возвращает валидный access token.
    /// Если access истёк — выполнит refresh (один раз на всех) и вернёт новый.
    public func validAccessToken() async throws -> String {
        guard let current = tokens else { throw AuthError.notLoggedIn }

        // Токен ещё годный — отдаём сразу
        if !current.isExpiredSoon {
            return current.accessToken
        }

        // Уже есть refresh в полёте — ждём его
        if let task = refreshTask {
            let refreshed = try await task.value
            return refreshed.accessToken
        }

        // Снимем snapshot refreshToken, чтобы не тащить current внутрь Task
        let task = makeRefreshTask(refreshToken: current.refreshToken)
        return try await completeRefresh(with: task)
    }

    /// Принудительный refresh после 401 от сервера, даже если expiresAt ещё не наступил.
    /// Используется клиентами, которые сами видят 401 (например, APIClient).
    public func refreshAccessTokenAfterUnauthorized() async throws -> String {
        guard let current = tokens else { throw AuthError.notLoggedIn }

        if let task = refreshTask {
            let refreshed = try await task.value
            return refreshed.accessToken
        }

        let task = makeRefreshTask(refreshToken: current.refreshToken)
        return try await completeRefresh(with: task)
    }

    /// Пример защищённого запроса (для демо): /auth/me
    /// Здесь добавлен retry на 401 (на случай, если сервер инвалидировал токен раньше expiresAt).
    public func fetchMe() async throws -> UserDTO {
        return try await authorizedRequest(
            path: "/auth/me",
            method: "GET",
            body: Optional<Data>.none,
            decode: UserDTO.self
        )
    }

    // MARK: - Private (authorized request with 401 retry)

    private func authorizedRequest<T: Decodable & Sendable>(
        path: String,
        method: String, 
        body: Data?,
        decode: T.Type
    ) async throws -> T {

        // 1) Первый запрос с текущим токеном
        do {
            let token = try await validAccessToken()
            return try await perform(path: path, method: method, token: token, body: body, decode: decode)
        } catch AuthError.unauthorized {
            // 2) На 401: принудительно делаем refresh, даже если expiresAt ещё не наступил.
            let token = try await refreshAccessTokenAfterUnauthorized()
            return try await perform(path: path, method: method, token: token, body: body, decode: decode)
        }
    }

    // MARK: - Refresh helpers

    private func makeRefreshTask(refreshToken: String) -> Task<Tokens, Swift.Error> {
        let url = baseURL.appendingPathComponent("/auth/refresh")

        let task = Task<Tokens, Swift.Error> {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            do {
                req.httpBody = try Self.encoder.encode(RefreshRequest(refreshToken: refreshToken))
            } catch {
                throw AuthError.encodingFailed
            }

            let (data, response) = try await URLSession.shared.data(for: req)
            let http = try requireHTTP(response)

            guard (200..<300).contains(http.statusCode) else {
                throw http.statusCode == 401 ? AuthError.unauthorized : AuthError.badResponse
            }

            let dto: RefreshResponse
            do {
                dto = try Self.decoder.decode(RefreshResponse.self, from: data)
            } catch {
                throw AuthError.decodingFailed
            }

            return Tokens(
                accessToken: dto.accessToken,
                refreshToken: dto.refreshToken,
                expiresAt: Date().addingTimeInterval(TimeInterval(dto.expiresInSeconds))
            )
        }

        return task
    }

    private func completeRefresh(with task: Task<Tokens, Swift.Error>) async throws -> String {
        refreshTask = task
        refreshCount += 1

        do {
            let refreshed = try await task.value
            tokens = refreshed
            refreshTask = nil
            try? tokenStore.save(refreshed)
            return refreshed.accessToken
        } catch {
            // refresh не удался — чистим состояние, чтобы приложение могло корректно перелогиниться
            refreshTask = nil
            tokens = nil
            try? tokenStore.clear()
            throw error
        }
    }

    private func perform<T: Decodable>(
        path: String,
        method: String,
        token: String,
        body: Data?,
        decode: T.Type
    ) async throws -> T {
        let url = baseURL.appendingPathComponent(path)

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: req)
        let http = try requireHTTP(response)

        guard (200..<300).contains(http.statusCode) else {
            throw http.statusCode == 401 ? AuthError.unauthorized : AuthError.badResponse
        }

        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw AuthError.decodingFailed
        }
    }

    private func requireHTTP(_ response: URLResponse) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else {
            throw AuthError.badResponse
        }
        return http
    }
}
