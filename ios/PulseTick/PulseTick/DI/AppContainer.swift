// In AppContainer.swift

import Foundation
import Domain
import AuthKit
import RealtimeKit
import NetworkKit // wherever APIClient lives

@MainActor
final class AppContainer {
    enum Environment { case simulator, device(hostIP: String) }

    let auth: AuthCoordinator
    let realtime: RealtimeClient
    let api: APIClient
    let historyRepository: HistoryRepository // Prefer a protocol-typed property
    let ticksRepository: TicksRepository
    // If protocol existential isn't desired, make this the concrete type.

    init(env: Environment) {
        let baseURL: URL
        let wsURL: URL

        switch env {
        case .simulator:
            baseURL = URL(string: "http://127.0.0.1:8080")!
            wsURL  = URL(string: "ws://127.0.0.1:8080/realtime")!
        case .device(let hostIP):
            baseURL = URL(string: "http://\(hostIP):8080")!
            wsURL  = URL(string: "ws://\(hostIP):8080/realtime")!
        }

        let tokenStore = KeychainTokenStore()

        auth     = AuthCoordinator(baseURL: baseURL, tokenStore: tokenStore)
        api      = APIClient(baseURL: baseURL, auth: auth)
        realtime = RealtimeClient(auth: auth, url: wsURL)

        // Use your concrete repository implementation here:
        // e.g. RemoteHistoryRepository(api: api)
        historyRepository = RemoteHistoryRepository(api: api)
        ticksRepository = TicksRepositoryImpl(realtime: realtime)
    }

    func makeSession() -> AppSession {
        AppSession(auth: auth)
    }

    func makeLoginViewModel() -> LoginViewModel {
        LoginViewModel(auth: auth)
    }

    func makeMarketViewModel() -> MarketViewModel {
        MarketViewModel(historyRepository: historyRepository, auth: auth, realtime: realtime, ticksRepository: ticksRepository)
    }
}
