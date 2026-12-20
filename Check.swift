import Foundation
@main struct Check {
    static func main() throws {
        var ledger = Ledger(previous:nil)
        precondition(ledger.entries.count == 41 && ledger.entries.allSatisfy { (30...130).contains($0.amount) })
        precondition(ledger.entries.reduce(Decimal.zero) { $0 + $1.amount } == 3300)
        precondition(ledger.balance("USDC") == 3300)
        let buy = Entry(kind:"Bought",asset:"BTC",amount:0.01,cost:300)
        precondition(ledger.apply(buy))
        precondition(!ledger.apply(buy))
        precondition(ledger.balance("BTC") == 0.134 && ledger.balance("USDC") == 3000)
        precondition(!ledger.apply(Entry(kind:"Sent",asset:"BTC",amount:1,recipient:"Test")))
        precondition(ledger.apply(Entry(kind:"Sent",asset:"BTC",amount:0.134,recipient:"Test")))
        let saved = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        precondition(saved.balance("BTC") == 0 && saved.entries.count == 43)
        var legacy = saved
        legacy.receiptSchedule = nil
        for i in legacy.entries.indices where legacy.entries[i].kind == "Received" {
            legacy.entries[i].date = Date()
        }
        precondition(legacy.migrateReceipts())
        precondition(!legacy.migrateReceipts() && legacy.balances == saved.balances)
        precondition(legacy.entries.map(\.id) == saved.entries.map(\.id))
        precondition(legacy.entries.map(\.date) == saved.entries.map(\.date))
        let dates = legacy.entries.filter { $0.kind == "Received" }.map(\.date)
        let formatter = ISO8601DateFormatter()
        let months = dates.map { formatter.string(from:$0).prefix(7) }
        precondition(months.first == "2026-11" && months.last == "2025-09")
        precondition(Set(months).count == 15 && dates == dates.sorted(by: >))
        let old = try JSONEncoder().encode(["USDC":"950"])
        precondition(Ledger(previous:old).balance("USDC") == 4250)
        print("Ledger checks passed")
    }
}
