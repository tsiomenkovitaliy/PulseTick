import Foundation
import Observation
import AuthKit

enum AppRoute: Equatable {
    case loading
    case login
    case main
}

@MainActor
@Observable
final class AppSession {
    var route: AppRoute = .loading

    private let auth: AuthCoordinator

    init(auth: AuthCoordinator) {
        self.auth = auth
    }

    func bootstrap() async {
        let tokens = await auth.getTokens()

        // Если токенов нет вообще — сразу уходим на экран логина.
        guard tokens != nil else {
            route = .login
            return
        }

        // Есть сохранённые токены — пробуем получить валидный access token.
        // Если access протух, внутри validAccessToken автоматически сходит на /auth/refresh
        // и обновит пару access/refresh (в том числе в Keychain).
        do {
            _ = try await auth.validAccessToken()
            route = .main
        } catch {
            // refresh/login не удались (401, network error, битый токен и т.п.) — чистим состояние и отправляем на логин.
            await auth.logout()
            route = .login
        }
    }

    func didLogin() {
        route = .main
    }

    func logout() async {
        await auth.logout()
        route = .login
    }
}

