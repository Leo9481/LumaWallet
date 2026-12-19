import SwiftUI
import Charts
import LocalAuthentication

struct Coin: Identifiable {
    let name: String
    let id: String
    let mark: String
    let tint: Color

    init(_ name: String, _ symbol: String, _ mark: String, _ color: Color) {
        self.name = name
        id = symbol
        self.mark = mark
        tint = color
    }

    var badge: some View {
        Text(mark).font(.title2.bold()).foregroundStyle(.white)
            .frame(width: 42, height: 42).background(tint.gradient, in: Circle())
    }
}

let coins = [
    Coin("Bitcoin","BTC","₿",.orange),
    Coin("Ethereum","ETH","♦",.indigo),
    Coin("Solana","SOL","≋",.purple),
    Coin("USD Coin","USDC","$",.blue),
    Coin("Tether","USDT","₮",.teal),
    Coin("XRP","XRP","X",.gray),
    Coin("Dogecoin","DOGE","Ð",.yellow),
    Coin("Cardano","ADA","₳",.blue),
    Coin("BNB","BNB","◇",.orange),
    Coin("Avalanche","AVAX","▲",.red),
    Coin("Chainlink","LINK","⬡",.blue),
    Coin("Litecoin","LTC","Ł",.gray)
]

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

struct DemoLabel: View {
    var body: some View {
        Text("Demo")
            .font(.subheadline.semibold())
            .foregroundStyle(.mint)
            .accessibilityLabel("Demo mode")
    }
}

struct Portfolio: View {
    @StateObject private var wallet = Wallet()
    @State private var page: ActionPage?
    @AppStorage("hidden") var hidden = false
    @State private var settings = false
    @State private var selected: Coin?
    @State private var range = 0

    var amounts: [String:String] {
        wallet.ledger.balances
    }
    func units(_ coin: Coin) -> Double { quantity(amounts[coin.id] ?? "") ?? 0 }
    @StateObject private var market = Market()
    @AppStorage("currency") var currency = "usd"
    @Environment(\.scenePhase) private var phase
    @State private var retry = 0

    func money(_ number: Double) -> String {
        number.formatted(.currency(code: currency.uppercased()).locale(Locale(identifier: "en_US")))
    }
    func price(_ coin: Coin) -> Double? { market.quote(coin.id, currency) }
    func value(_ coin: Coin) -> Double { units(coin) * (price(coin) ?? 0) }
    var symbols: [String] { assets.map(\.id).sorted() }
    var chartKey: String {
        [currency, String(range), String(retry), symbols.joined(), String(phase == .active)].joined(separator: "-")
    }
    var status: String {
        guard let time = symbols.compactMap({market.quote($0,"last_updated_at")}).min() else {
            return symbols.isEmpty ? "No holdings" : "Quotes unavailable · Pull to refresh"
        }
        let date = Date(timeIntervalSince1970: time)
        let cached = market.offline || Date().timeIntervalSince(date) > 300
        return (cached ? "Cached · " : "Updated · ") + date.formatted(date: .abbreviated, time: .shortened)
    }
    var assets: [Coin] { coins.filter { units($0) > 0 }.sorted { value($0) > value($1) } }

    func history(_ list: [Coin]) -> [Double] {
        let days = periods[range]
        guard let end = list.compactMap({ market.quote($0.id,"last_updated_at") }).min() else { return [] }
        var result = [Double](repeating: 0, count: days == 365 ? 365 : 144)
        for coin in list {
            let key = "\(coin.id)-\(currency)-\(days)"
            guard let samples = market.curves[key]?.samples(end: end, days: days) else { return [] }
            let amount = units(coin)
            for i in result.indices { result[i] += samples[i]*amount }
        }
        result.append(list.reduce(0) { $0 + value($1) })
        return result
    }

    func summary(_ list: [Coin]) -> some View {
        let series = history(list)
        let total = list.reduce(0.0) { $0 + value($1) }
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
            Text(hidden ? "••••••" : (list.contains { price($0) == nil } ? "—" : money(total)))
                .font(.system(size: 43, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.45).lineLimit(1)
            Text(status).font(.caption).foregroundStyle(.secondary)
            if series.isEmpty {
                Group {
                    if market.loading { ProgressView() }
                    else { Text(list.isEmpty ? "No positions" : "Chart unavailable").foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, minHeight: 180)
            } else {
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
            }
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
                    HStack(spacing: 10) {
                        ForEach(ActionPage.allCases) { action in
                            Button { page = action } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: action.icon).font(.title3.bold())
                                    Text(action.rawValue).font(.caption.bold())
                                }.frame(maxWidth: .infinity).padding(.vertical, 12)
                                 .background(Color.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                            }
                        }
                    }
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
                                    if let change = market.quote(coin.id, currency + "_24h_change") {
                                        Text(change/100, format: .percent.precision(.fractionLength(2)))
                                        .foregroundStyle(change < 0 ? Color.pink : Color.mint).font(.caption)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(hidden ? "••••" : (price(coin) == nil ? "—" : money(value(coin)))).bold()
                                    Text(hidden ? coin.id : "\(amounts[coin.id] ?? "") \(coin.id)")
                                        .foregroundStyle(.secondary).font(.subheadline)
                                }
                            }.lineLimit(1).minimumScaleFactor(0.6).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(20)
            }
            .refreshable {
                await market.refresh(force: true)
                retry += 1
            }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await market.refresh(force: true)
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
            .task(id: chartKey) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await market.load(symbols, currency: currency, days: periods[range])
                    do { try await Task.sleep(for: .seconds(300)) } catch { return }
                }
            }
            .background(LinearGradient(colors: [Color.indigo.opacity(0.2), .black], startPoint: .topLeading, endPoint: .center))
            .navigationTitle("Luma").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { DemoLabel() }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                }
            }
            .sheet(isPresented: $settings) { SettingsView(data: wallet.settingsData, hidden: $hidden) }
            .sheet(item: $page) { Activity(page: $0, wallet: wallet, market: market) }
            .sheet(item: $selected) { coin in
                VStack(spacing: 18) {
                    coin.badge
                    Text(coin.name).font(.headline)
                    summary([coin])
                    if let unit = price(coin) {
                        Text("Unit price  " + unit.formatted(.currency(code: currency.uppercased()).precision(.fractionLength(2...6))))
                    }
                    Text("Market data by CoinGecko").font(.caption).foregroundStyle(.secondary)
                }.padding(24).presentationDetents([.fraction(0.8),.large]).presentationDragIndicator(.visible)
            }
        }
    }
}

struct SettingsView: View {
    @AppStorage("currency") var currency = "usd"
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
                Picker("Currency", selection: $currency) {
                    Text("USD").tag("usd")
                    Text("EUR").tag("eur")
                    Text("GBP").tag("gbp")
                }
                Button { Task { await unlock() } } label: {
                    Label("Advanced", systemImage: "faceid")
                }.disabled(context != nil)
                Section("About Luma") {
                    Text("Simulated holdings. Charts use current quantities throughout. Asset changes cover 24 hours. No funds or transfers.").font(.footnote)
                    Link("Market data by CoinGecko", destination: URL(string: "https://www.coingecko.com")!)
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .alert("Face ID required", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Check Face ID enrollment and app permissions, then try again.") }
            .sheet(isPresented: $editing, onDismiss: lock) {
                editor
            }
        }
        .onChange(of: phase) { _, next in if next == .background { lock() } }
        .onDisappear { lock() }
    }

    private func holdingRow(_ coin: Coin) -> some View {
        let amount = Binding<String>(
            get: { draft[coin.id] ?? "" },
            set: { draft[coin.id] = $0 }
        )
        return HStack {
            Text(coin.id).bold()
            TextField("0", text: amount)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .accessibilityLabel(coin.name)
            if quantity(draft[coin.id] ?? "") == nil {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.red)
            }
        }
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section("Holdings · clear a field to remove") {
                    ForEach(coins) { coin in
                        holdingRow(coin)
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
