import SwiftUI
import Observation
import RealtimeKit
import Domain

struct ContentView: View {
    @Bindable var vm: MarketViewModel

    init(vm: MarketViewModel) {
        self._vm = Bindable(vm)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                MarketBackground()

                VStack(spacing: 16) {
                    MarketHeaderView(
                        symbol: vm.selectedSymbol,
                        userName: vm.userName,
                        wsState: vm.wsState
                    )

                    SymbolStripView(
                        symbols: vm.availableSymbols,
                        selected: vm.selectedSymbol,
                        onSelect: vm.selectSymbol(_:)
                    )

                    LastPriceCardView(
                        lastPrice: vm.candles.last?.close
                    )

                    MarketChartPanel(candles: vm.candles)

                    ActivityPanel(
                        logLines: vm.log,
                        onDisconnect: vm.disconnectWS
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("PulseTick")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                }
            }
        }
        .onAppear {
            vm.connectWS()
        }
        .onDisappear { vm.shutdown() }
    }
}

// MARK: - Building Blocks

private struct MarketBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color.black,
                Color(red: 9/255, green: 15/255, blue: 25/255)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

private struct MarketHeaderView: View {
    let symbol: String
    let userName: String
    let wsState: String

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(symbol)
                    .font(.title2.bold())
                    .foregroundStyle(.white)

                Text("User: \(userName)")
                    .font(.caption)
                    .foregroundStyle(.gray)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Circle()
                    .fill(wsState == RealtimeClient.State.connected.rawValue ? Color.green : Color.red)
                    .frame(width: 8, height: 8)

                Text(wsState.uppercased())
                    .font(.caption2)
                    .foregroundStyle(.gray)
            }
        }
    }
}

private struct SymbolStripView: View {
    let symbols: [String]
    let selected: String
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(symbols, id: \.self) { symbol in
                    Button {
                        onSelect(symbol)
                    } label: {
                        Text(symbol)
                            .font(.subheadline.bold())
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .background(
                                RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                                    .fill(symbol == selected ? Color.yellow.opacity(0.25) : Color.white.opacity(0.06))
                            )
                            .foregroundStyle(symbol == selected ? Color.yellow : Color.white)
                    }
                }
            }
        }
    }
}

private struct LastPriceCardView: View {
    let lastPrice: Double?

    var body: some View {
        RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
            .fill(Color.white.opacity(0.04))
            .overlay(
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last price")
                            .font(.caption)
                            .foregroundStyle(.gray)
                        Text(formattedPrice)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }

                    Spacer()

                    // Placeholder для будущих 24h high/low/volume, как у Binance
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("24h High")
                            .font(.caption2)
                            .foregroundStyle(.gray)
                        Text("--")
                            .font(.caption)
                            .foregroundStyle(.white)

                        Text("24h Low")
                            .font(.caption2)
                            .foregroundStyle(.gray)
                        Text("--")
                            .font(.caption)
                            .foregroundStyle(.white)
                    }
                }
                .padding()
            )
            .frame(maxWidth: .infinity)
            .frame(height: 84)
    }

    private var formattedPrice: String {
        guard let lastPrice else { return "--" }
        return String(format: "%.5f", lastPrice)
    }
}

private struct MarketChartPanel: View {
    let candles: [Candle]

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Chart")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                Spacer()
                // Placeholder под выбор таймфрейма (1m/5m/15m…)
                Text("1m")
                    .font(.caption)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                            .fill(Color.white.opacity(0.06))
                    )
                    .foregroundStyle(.white)
            }

            CandlestickChartView(candles: candles)
                .frame(height: 300)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                        .fill(Color.white.opacity(0.02))
                )
        }
    }
}

private struct ActivityPanel: View {
    let logLines: [String]
    let onDisconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Activity")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                Spacer()
                Button(role: .none) {
                    onDisconnect()
                } label: {
                    Text("Disconnect")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(logLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2)
                            .foregroundStyle(.gray)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(maxHeight: 160)
    }
}
