public protocol AuthRepository {
    func login(username: String, password: String) async throws -> User
    func currentUser() async throws -> User
}