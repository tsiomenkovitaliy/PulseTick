public enum AuthKit {
    /// Namespace для публичных типов и сервисов аутентификации:
    /// - `AuthTokens` — модель токенов (access/refresh/expiry)
    /// - `AuthUser`   — публичная модель пользователя
    /// - `TokenStore` / `KeychainTokenStore` — абстракция над хранилищем токенов
    /// - `AuthCoordinator` — единая точка входа для login/refresh/authorized-запросов.
}
