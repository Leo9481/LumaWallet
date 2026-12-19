import SwiftUI
import Charts
import LocalAuthentication

struct Coin: Identifiable {
    let name: String
    let id: String
    let mark: String
    let tint: Color
    let price: Double
    let change: Double

    init(_ name: String, _ symbol: String, _ mark: String, _ color: Color, _ price: Double, _ change: Double) {
        self.name = name
        id = symbol
        self.mark = mark
        tint = color
        self.price = price
        self.change = change
    }

    var badge: some View {
        Text(mark).font(.title2.bold()).foregroundStyle(.white)
            .frame(width: 42, height: 42).background(tint.gradient, in: Circle())
    }
}

let coins = [
    Coin("Bitcoin","BTC","₿",.orange,94251.30,2.38),
    Coin("Ethereum","ETH","♦",.indigo,3271.51,3.54),
    Coin("Solana","SOL","≋",.purple,172.91,-1.47),
    Coin("USD Coin","USDC","$",.blue,1,0),
    Coin("Tether","USDT","₮",.teal,1,0),
    Coin("XRP","XRP","X",.gray,2.31,1.08),
    Coin("Dogecoin","DOGE","Ð",.yellow,0.2714,-2.61),
    Coin("Cardano","ADA","₳",.blue,0.913,3.11),
    Coin("BNB","BNB","◇",.orange,658.43,1.7),
    Coin("Avalanche","AVAX","▲",.red,35.18,-0.83),
    Coin("Chainlink","LINK","⬡",.blue,21.32,4.7),
    Coin("Litecoin","LTC","Ł",.gray,102.94,1.28)
]

func money(_ number: Double) -> String {
    number.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
}

func quantity(_ input: String) -> Double? {
    if input.isEmpty { return 0 }
    let raw = input.replacingOccurrences(of: ",", with: ".")
    guard raw.allSatisfy({ "0123456789.".contains($0) }),
          let value = Double(raw), value.isFinite, value <= 1e12 else { return nil }
    return value
}

@main
struct Luma: App {
    var body: some Scene {
        WindowGroup { Portfolio().preferredColorScheme(.dark).tint(.mint) }
    }
}

struct Portfolio: View {
    @AppStorage("positions") var data = try! JSONEncoder().encode(["BTC":"0.124","ETH":"2.45","SOL":"18","USDC":"950"])
    @AppStorage("hidden") var hidden = false
    @State private var settings = false
    @State private var selected: Coin?
    @State private var range = 0

    var amounts: [String:String] {
        (try? JSONDecoder().decode([String:String].self, from: data)) ?? [:]
    }
    func units(_ coin: Coin) -> Double { quantity(amounts[coin.id] ?? "") ?? 0 }
    func value(_ coin: Coin) -> Double { units(coin) * coin.price }
    var assets: [Coin] { coins.filter { units($0) > 0 }.sorted { value($0) > value($1) } }

    func history(_ list: [Coin]) -> [Double] {
        let scale = [1.0,2.7,5.1,10.0][range]
        return (0...96).map { index in
            let t = Double(index)/96
            return list.reduce(0.0) { result, coin in
                let phase = Double(coin.id.utf8.first ?? 0)
                let noise = sin(17*t+phase) + 0.6*sin(49*t) + 0.35*cos(139*t+phase)
                let start = 1/(1+scale*coin.change/100)
                let wiggle = abs(coin.change)*0.004*scale*noise*sin(.pi*t)
                return result + value(coin)*(start+(1-start)*t+wiggle)
            }
        }
    }

    func summary(_ list: [Coin]) -> some View {
        let series = history(list)
        let total = series.last ?? 0
        let first = series.first ?? 0
        let delta = total-first
        let color: Color = delta >= 0 ? .mint : .pink
        let low = series.min() ?? 0
        let high = series.max() ?? 0
        let floorValue = low - max((high-low)*0.15,0.01)
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Total balance").foregroundStyle(.secondary)
                Button { hidden.toggle() } label: {
                    Image(systemName: hidden ? "eye.slash" : "eye")
                }.accessibilityLabel(hidden ? "Show balances" : "Hide balances")
            }
            Text(hidden ? "••••••" : money(total))
                .font(.system(size: 43, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.45).lineLimit(1)
            HStack {
                Image(systemName: delta >= 0 ? "arrow.up.right" : "arrow.down.right")
                if !hidden { Text(money(abs(delta))) }
                Text((first > 0 ? delta/first : 0).formatted(.percent.precision(.fractionLength(2))))
            }.font(.subheadline.bold()).foregroundStyle(color)
            Chart(series.indices, id: \.self) { i in
                AreaMark(x: .value("Time", i), yStart: .value("Base", floorValue), yEnd: .value("Balance", series[i]))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.32),.clear], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", i), y: .value("Balance", series[i]))
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.4, lineJoin: .round))
            }
            .chartYScale(domain: floorValue...(high+0.01))
            .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 154)
            .accessibilityHidden(hidden)
            Picker("Period", selection: $range) {
                Text("1D").tag(0)
                Text("1W").tag(1)
                Text("1M").tag(2)
                Text("1Y").tag(3)
            }.pickerStyle(.segmented)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    summary(assets)
                    Text("Assets").font(.title2.bold())
                    if assets.isEmpty {
                        ContentUnavailableView("No assets", systemImage: "wallet.bifold")
                    }
                    ForEach(assets) { coin in
                        Button { selected = coin } label: {
                            HStack(spacing: 12) {
                                coin.badge
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(coin.name).bold()
                                    Text(coin.change/100, format: .percent.precision(.fractionLength(2)))
                                        .foregroundStyle(coin.change < 0 ? Color.pink : Color.mint).font(.caption)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(hidden ? "••••" : money(value(coin))).bold()
                                    Text(hidden ? coin.id : "\(amounts[coin.id] ?? "") \(coin.id)")
                                        .foregroundStyle(.secondary).font(.subheadline)
                                }
                            }.lineLimit(1).minimumScaleFactor(0.6).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(20)
            }
            .background(LinearGradient(colors: [Color.indigo.opacity(0.2), .black], startPoint: .topLeading, endPoint: .center))
            .navigationTitle("Luma").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Text("Demo").font(.caption.bold()).foregroundStyle(.secondary) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                }
            }
            .sheet(isPresented: $settings) { SettingsView(data: $data, hidden: $hidden) }
            .sheet(item: $selected) { coin in
                VStack(spacing: 18) {
                    coin.badge
                    Text(coin.name + " · Demo").font(.headline)
                    summary([coin])
                    Text("Unit price  " + coin.price.formatted(.currency(code: "USD").precision(.fractionLength(2...4))))
                    Text("Simulated market data").font(.caption).foregroundStyle(.secondary)
                }.padding(24).presentationDetents([.fraction(0.8),.large]).presentationDragIndicator(.visible)
            }
        }
    }
}

struct SettingsView: View {
    @Binding var data: Data
    @Binding var hidden: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var draft: [String:String] = [:]
    @State private var editing = false
    @State private var context: LAContext?
    @State private var failed = false

    @MainActor private func unlock() async {
        guard context == nil else { return }
        let auth = LAContext()
        auth.localizedFallbackTitle = ""
        guard auth.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
              auth.biometryType == .faceID else { failed = true; return }
        context = auth
        defer { if context === auth { context = nil } }
        do {
            let passed = try await auth.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                        localizedReason: "Open Advanced settings")
            guard passed, context === auth, phase != .background else { return }
            draft = try JSONDecoder().decode([String:String].self, from: data)
            editing = true
        } catch {
            if context === auth { failed = true }
        }
    }

    private func lock() {
        context?.invalidate()
        context = nil
        editing = false
        draft = [:]
    }

    var body: some View {
        NavigationStack {
            Form {
                Toggle("Hide balances", isOn: $hidden)
                LabeledContent("Currency", value: "USD")
                Button { Task { await unlock() } } label: {
                    Label("Advanced", systemImage: "faceid")
                }.disabled(context != nil)
                Section("About Luma") {
                    Text("Offline demo with simulated holdings, prices and charts. No funds or transfers.")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .alert("Face ID required", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Check Face ID enrollment and app permissions, then try again.") }
            .sheet(isPresented: $editing, onDismiss: lock) {
                NavigationStack {
                    Form {
                        Section("Holdings · clear a field to remove") {
                            ForEach(coins) { coin in
                                HStack {
                                    Text(coin.id).bold()
                                    TextField("0", text: $draft[coin.id, default: ""])
                                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                        .accessibilityLabel(coin.name)
                                    if quantity(draft[coin.id] ?? "") == nil {
                                        Image(systemName: "exclamationmark.circle").foregroundStyle(.red)
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle("Advanced")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                if let encoded = try? JSONEncoder().encode(draft) {
                                    data = encoded
                                    editing = false
                                }
                            }.disabled(draft.values.contains { quantity($0) == nil })
                        }
                    }
                }.opacity(phase == .active ? 1 : 0)
            }
        }
        .onChange(of: phase) { _, next in if next == .background { lock() } }
        .onDisappear { lock() }
    }
}
