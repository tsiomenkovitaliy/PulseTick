import SwiftUI

struct RootView: View {
    @State var session: AppSession

    let makeLoginVM: () -> LoginViewModel
    let makeMarketVM: () -> MarketViewModel

    var body: some View {
        Group {
            switch session.route {
            case .loading:
                ProgressView()
                    .task {
                        await session.bootstrap()
                    }

            case .login:
                LoginView(vm: makeLoginVM()) {
                    session.didLogin()
                }

            case .main:
                ContentView(vm: makeMarketVM())
            }
        }
    }
}

