import SwiftUI

@main
struct PulseTickApp: App {
    @State private var container = AppContainer(env: .simulator)

    var body: some Scene {
        WindowGroup {
            ContentView(vm: container.makeDemoViewModel())
        }
    }
}
