import SwiftUI
import LocalAuthentication

@MainActor final class Wallet: ObservableObject {
    @Published private(set) var ledger: Ledger
    init() {
        let defaults = UserDefaults.standard
        if let bytes = defaults.data(forKey:"ledger"),
           var saved = try? JSONDecoder().decode(Ledger.self, from:bytes) {
            let changed = saved.migrateReceipts()
            ledger = saved
            if changed { save(saved) }
        } else {
            ledger = Ledger(previous:defaults.data(forKey:"positions"))
            save(ledger)
        }
    }

    private func save(_ next: Ledger) {
        guard let bytes = try? JSONEncoder().encode(next) else { return }
        UserDefaults.standard.set(bytes, forKey:"ledger")
        ledger = next
    }

    var settingsData: Binding<Data> {
        Binding(get: { (try? JSONEncoder().encode(self.ledger.balances)) ?? Data() },
                set: { bytes in
            guard let amounts = try? JSONDecoder().decode([String:String].self, from:bytes) else { return }
            var next = self.ledger
            next.balances = amounts
            self.save(next)
        })
    }

    func submit(_ entry: Entry) -> Bool {
        var next = ledger
        guard next.apply(entry) else { return false }
        save(next)
        return ledger.entries.first?.id == entry.id
    }
}

enum ActionPage: String, Identifiable, CaseIterable {
    case buy = "Buy", send = "Send", history = "History"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .buy: return "plus"
        case .send: return "arrow.up.right"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

struct Activity: View {
    let page: ActionPage
    @ObservedObject var wallet: Wallet
    @ObservedObject var market: Market
    @Environment(\.dismiss) var dismiss
    @AppStorage("hidden") var hidden = false
    @State private var asset = "BTC"
    @State private var input = ""
    @State private var recipient = ""
    @State private var review = false
    @State private var pending: Entry?
    @State private var failed = false
    @State private var completed = false

    var buying: Bool { page == .buy }
    var source: String { buying ? "USDC" : asset }
    var available: Decimal { wallet.ledger.balance(source) }
    var amount: Decimal { number(input) ?? 0 }
    var name: String { recipient.trimmingCharacters(in:.whitespacesAndNewlines) }
    var order: Entry? {
        guard amount > 0, amount <= available else { return nil }
        if buying {
            guard let usd = market.quote(asset,"usd"), let stable = market.quote("USDC","usd"),
                  let stamp = market.quote(asset,"last_updated_at"),
                  let stableStamp = market.quote("USDC","last_updated_at"),
                  Date().timeIntervalSince1970 - min(stamp,stableStamp) < 300 else { return nil }
            var raw = amount * Decimal(stable) / Decimal(usd)
            var rounded = Decimal()
            NSDecimalRound(&rounded,&raw,8,.down)
            guard rounded > 0 else { return nil }
            return Entry(kind:"Bought",asset:asset,amount:rounded,cost:amount)
        }
        guard !name.isEmpty else { return nil }
        return Entry(kind:"Sent",asset:asset,amount:amount,recipient:name)
    }

    var body: some View {
        NavigationStack {
            Group {
                if page == .history || completed { history } else { trade }
            }
            .navigationTitle(completed ? "History" : page.rawValue)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
                if page == .history || completed {
                    ToolbarItem(placement: .topBarLeading) { DemoLabel() }
                }
            }
        }
    }

    @Environment(\.scenePhase) private var phase
    @State private var auth: LAContext?
    @State private var detail: Entry?
    @State private var authFailed = false

    @MainActor private func unlock(_ item: Entry) async {
        guard auth == nil, detail == nil, phase == .active else { return }
        let context = LAContext()
        context.localizedFallbackTitle = ""
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
              context.biometryType == .faceID else { authFailed = true; return }
        auth = context
        defer {
            context.invalidate()
            if auth === context { auth = nil }
        }
        do {
            let passed = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "View this transaction’s details")
            guard passed, auth === context, phase != .background else { return }
            detail = item
        } catch {
            if auth === context, ![LAError.userCancel, .systemCancel, .appCancel].contains((error as? LAError)?.code ?? .authenticationFailed) {
                authFailed = true
            }
        }
    }

    private func lockDetails() {
        auth?.invalidate()
        auth = nil
        detail = nil
    }

    private var history: some View {
        List(wallet.ledger.entries) { item in
            Button {
                Task { await unlock(item) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: item.kind == "Sent" ? "arrow.up.right" : "arrow.down.left")
                        .frame(width: 36,height: 36).background(.thinMaterial,in: Circle())
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.kind).bold()
                        Text(item.date.formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(hidden ? "••••" : (item.kind == "Sent" ? "−" : "+") + item.amount.description + " " + item.asset)
                        .foregroundStyle(item.kind == "Sent" ? Color.primary : Color.mint)
                        .minimumScaleFactor(0.55).lineLimit(1)
                    Image(systemName:"faceid").foregroundStyle(.secondary)
                }.padding(.vertical,4).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(auth != nil)
             .accessibilityHint("Requires Face ID to open details")
        }
        .sheet(item: $detail) { item in
            NavigationStack {
                Form {
                    Section {
                        LabeledContent("Type", value: item.kind)
                        LabeledContent("Amount", value: item.amount.description + " " + item.asset)
                        if let cost = item.cost { LabeledContent("Paid", value: cost.description + " USDC") }
                        if let name = item.recipient { LabeledContent("Recipient", value: name) }
                        LabeledContent("Date", value: item.date.formatted(date:.long,time:.standard))
                    } footer: {
                        Text("Simulated transaction. No funds transferred.")
                    }
                }
                .navigationTitle("Transaction details").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { detail = nil } }
            }.opacity(phase == .active ? 1 : 0)
        }
        .alert("Face ID required", isPresented:$authFailed) {
            Button("OK",role:.cancel) {}
        } message: { Text("Check Face ID enrollment and app permissions, then try again.") }
        .onChange(of: phase) { _, next in
            if next == .background { lockDetails() }
        }
        .onDisappear { lockDetails() }
    }

    private var trade: some View {
        Form {
            Section {
                Picker("Asset", selection:$asset) {
                    ForEach(coins.filter { !buying || $0.id != "USDC" }) { coin in
                        Text(coin.name).tag(coin.id)
                    }
                }
                if !buying { TextField("Recipient nickname", text:$recipient) }
                HStack {
                    TextField("Amount",text:$input).keyboardType(.decimalPad)
                    Text(source)
                    Button("Max") { input = available.description }.buttonStyle(.borderless)
                }
                LabeledContent("Available",value:hidden ? "••••" : available.description + " " + source)
                if amount > available {
                    Text("Insufficient balance").foregroundStyle(.pink)
                } else if buying && amount > 0 {
                    if let entry = order {
                        LabeledContent("You get",value:entry.amount.description + " " + asset)
                    } else { Text("Check the amount or refresh market prices.").font(.footnote) }
                }
            }
            Section {
                Button(buying ? "Review purchase" : "Review send") { pending = order; review = pending != nil }
                    .disabled(order == nil)
            } footer: {
                Text("Simulation only. No payment or blockchain transfer will occur.")
            }
        }
        .onChange(of:asset) { _,_ in input = "" }
        .alert("Confirm simulation",isPresented:$review,presenting:pending) { entry in
            Button("Confirm") {
                if wallet.submit(entry) { completed = true } else { failed = true }
            }
            Button("Cancel",role:.cancel) {}
        } message: { entry in
            if let cost = entry.cost {
                Text("Spend \(cost.description) USDC for \(entry.amount.description) \(entry.asset)?")
            } else {
                Text("Send \(entry.amount.description) \(entry.asset) to \(name)?")
            }
        }
        .alert("Could not update balance",isPresented:$failed) { Button("OK") {} }
    }
}
