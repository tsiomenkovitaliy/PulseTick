import SwiftUI
import Observation

struct ContentView: View {
    @Bindable var vm: MarketViewModel

    init(vm: MarketViewModel) {
        self._vm = Bindable(vm)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("User: \(vm.userName)")
                    Spacer()
                    Text("WS: \(vm.wsState)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                // поля для ввода username/password
                TextField("Username", text: $vm.username)
                    .textFieldStyle(.roundedBorder)
                SecureField("Password", text: $vm.password)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 10) {
                    Button("Login")     { vm.login() }
                    Button("Connect WS") { vm.connectWS() }
                    Button("Disconnect") { vm.disconnectWS() }
                }
                .buttonStyle(.bordered)

                // график свечей
                CandlesChartView(candles: vm.candles)
                    .frame(height: 260)

                Divider()

                // лог
                List {
                    ForEach(Array(vm.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding()
            .navigationTitle("PulseTick")
        }
        .onDisappear { vm.shutdown() }
    }
}
