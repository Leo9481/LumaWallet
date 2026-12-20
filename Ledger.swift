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
    var receiptSchedule: Int?

    static func sampleDate(_ index: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let group = index * 15 / 41
        let first = (group * 41 + 14) / 15
        let month = 8 + 14 - group
        let day = [24, 14, 5][index - first]
        return calendar.date(from: DateComponents(year: 2025 + month / 12, month: month % 12 + 1,
            day: day, hour: 8 + index * 7 % 12, minute: index * 23 % 60))!
    }

    mutating func migrateReceipts() -> Bool {
        guard receiptSchedule == nil else { return false }
        let indices = entries.indices.filter { entries[$0].kind == "Received" && entries[$0].asset == "USDC" }
        guard indices.count == 41 else { return false }
        for (i, slot) in indices.enumerated() { entries[slot].date = Self.sampleDate(i) }
        entries.sort { $0.date > $1.date }
        receiptSchedule = 1
        return true
    }

    init(previous: Data?) {
        balances = previous.flatMap { try? JSONDecoder().decode([String:String].self, from: $0) }
            ?? ["BTC":"0.124","ETH":"2.45","SOL":"18"]
        let values = [30,94,58,125,76,45,103,87,68,118,52,98,36,81,69,114,42,73,55,89]
        let amounts = values + values.reversed().map { 160-$0 } + [100]
        receiptSchedule = 1
        for (i, amount) in amounts.enumerated() {
            entries.append(Entry(date: Self.sampleDate(i), kind:"Received", asset:"USDC", amount:Decimal(amount)))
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
        entries.insert(entry, at: entries.firstIndex { $0.date <= entry.date } ?? entries.endIndex)
        return true
    }
}
