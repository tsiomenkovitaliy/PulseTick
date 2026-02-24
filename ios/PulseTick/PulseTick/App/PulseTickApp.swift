import SwiftUI

@main
struct PulseTickApp: App {
    @State private var container = AppContainer(env: .simulator)

    var body: some Scene {
        WindowGroup {
            RootView(
                session: container.makeSession(),
                makeLoginVM: { container.makeLoginViewModel() },
                makeMarketVM: { container.makeMarketViewModel() }
            )
        }
    }
}
