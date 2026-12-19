import Foundation

func number(_ text: String) -> Decimal? {
    let raw = text.replacingOccurrences(of: ",", with: ".")
    guard raw.allSatisfy({ "0123456789.".contains($0) }),
          raw.filter({ $0 == "." }).count <= 1,
          raw.contains(where: { $0.isNumber }),
          let value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")),
          value >= 0, value <= 2_000_000_000_000 else { return nil }
    return value
}

struct Entry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let kind: String
    let asset: String
    let amount: Decimal
    var cost: Decimal?
    var recipient: String?
}

struct Ledger: Codable {
    var balances: [String:String]
    var entries: [Entry] = []

    init(previous: Data?) {
        balances = previous.flatMap { try? JSONDecoder().decode([String:String].self, from: $0) }
            ?? ["BTC":"0.124","ETH":"2.45","SOL":"18"]
        let values = [30,94,58,125,76,45,103,87,68,118,52,98,36,81,69,114,42,73,55,89]
        let amounts = values + values.reversed().map { 160-$0 } + [100]
        let now = Date()
        for (i, amount) in amounts.enumerated() {
            let age = 7200 + i*128000 + (i*47323)%74000
            entries.append(Entry(date: now.addingTimeInterval(-Double(age)), kind:"Received", asset:"USDC", amount:Decimal(amount)))
        }
        balances["USDC"] = (balance("USDC") + Decimal(amounts.reduce(0,+))).description
    }

    func balance(_ id: String) -> Decimal { number(balances[id] ?? "") ?? 0 }

    mutating func apply(_ entry: Entry) -> Bool {
        guard entry.amount > 0, !entries.contains(where: { $0.id == entry.id }) else { return false }
        let current = balance(entry.asset)
        if entry.kind == "Bought", let cost = entry.cost {
            guard entry.asset != "USDC", cost > 0, cost <= balance("USDC"),
                  current + entry.amount <= 1_000_000_000_000 else { return false }
            balances["USDC"] = (balance("USDC") - cost).description
            balances[entry.asset] = (current + entry.amount).description
        } else if entry.kind == "Sent", entry.amount <= current, entry.recipient?.isEmpty == false {
            balances[entry.asset] = (current - entry.amount).description
        } else { return false }
        entries.insert(entry, at: 0)
        return true
    }
}
