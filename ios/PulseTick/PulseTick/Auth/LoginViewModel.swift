import Foundation
import Observation
import AuthKit

@MainActor
@Observable
final class LoginViewModel {
    var username: String = "emilys"
    var password: String = "emilyspass"
    var isLoading: Bool = false
    var errorText: String?

    private let auth: AuthCoordinator

    init(auth: AuthCoordinator) {
        self.auth = auth
    }

    func login() async -> Bool {
        isLoading = true
        errorText = nil
        defer { isLoading = false }

        do {
            _ = try await auth.login(username: username, password: password)
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }
}

