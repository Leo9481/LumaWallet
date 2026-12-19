import Foundation
import Combine

let providers = ["BTC":"bitcoin","ETH":"ethereum","SOL":"solana","USDC":"usd-coin",
                 "USDT":"tether","XRP":"ripple","DOGE":"dogecoin","ADA":"cardano",
                 "BNB":"binancecoin","AVAX":"avalanche-2","LINK":"chainlink","LTC":"litecoin"]
let periods = [1,7,30,365]
typealias Quotes = [String:[String:Double?]]

struct Curve: Codable {
    let prices: [[Double]]

    // Resample each asset at the same timestamps before adding position values.
    func samples(end: Double, days: Int) -> [Double]? {
        let span = Double(days) * 86400
        let count = days == 365 ? 365 : 144
        let tolerance = days == 365 ? 90000.0 : (days == 1 ? 1200.0 : 7200.0)
        guard let first = prices.first, let last = prices.last,
              first[0]/1000 <= end-span+tolerance, last[0]/1000 >= end-tolerance else { return nil }
        var index = 0
        var result = [Double]()
        for i in 0..<count {
            let time = (end - span * Double(count-i)/Double(count))*1000
            while index+1 < prices.count && prices[index+1][0] <= time { index += 1 }
            let a = prices[index]
            let b = prices[min(index+1, prices.count-1)]
            if min(abs(time-a[0]),abs(time-b[0])) > tolerance*1000 { return nil }
            let fraction = min(1,max(0,(time-a[0])/max(1,b[0]-a[0])))
            result.append(a[1]+fraction*(b[1]-a[1]))
        }
        return result
    }
}

@MainActor final class Market: ObservableObject {
    @Published var quotes: Quotes = [:]
    @Published var curves: [String:Curve] = [:]
    @Published var offline = true
    @Published var loading = false
    private var lastFetch = Date.distantPast
    private var fetching = false
    private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: "quotes"),
           let saved = try? JSONDecoder().decode(Quotes.self, from: data) { quotes = saved }
    }

    func quote(_ symbol: String, _ key: String) -> Double? {
        guard let id = providers[symbol], let fields = quotes[id] else { return nil }
        return fields[key] ?? nil
    }

    private func fetch<T: Decodable>(_ path: String) async throws -> T {
        let url = URL(string: "https://api.coingecko.com/api/v3/" + path)!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func refresh(force: Bool = false) async {
        guard !fetching, force || Date().timeIntervalSince(lastFetch) > 55 else { return }
        fetching = true
        defer { fetching = false }
        do {
            let ids = coins.compactMap { providers[$0.id] }.joined(separator: ",")
            let fresh: Quotes = try await fetch("simple/price?ids=\(ids)&vs_currencies=usd,eur,gbp&include_24hr_change=true&include_last_updated_at=true")
            for id in providers.values {
                guard let row = fresh[id], ["usd","eur","gbp","last_updated_at"].allSatisfy({ (row[$0] ?? nil) ?? 0 > 0 }) else {
                    throw URLError(.cannotParseResponse)
                }
            }
            quotes = fresh
            defaults.set(try JSONEncoder().encode(fresh), forKey: "quotes")
            offline = false
            lastFetch = Date()
        } catch { if !Task.isCancelled { offline = true } }
    }

    func load(_ symbols: [String], currency: String, days: Int) async {
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        for symbol in symbols {
            let key = "\(symbol)-\(currency)-\(days)"
            guard let id = providers[symbol], !Task.isCancelled else { return }
            if curves[key] == nil, let data = defaults.data(forKey: key) {
                curves[key] = try? JSONDecoder().decode(Curve.self, from: data)
            }
            let lifetime = days == 1 ? 300.0 : (days == 365 ? 21600.0 : 1800.0)
            if let stamp = curves[key]?.prices.last?.first, Date().timeIntervalSince1970-stamp/1000 < lifetime { continue }
            do {
                let fresh: Curve = try await fetch("coins/\(id)/market_chart?vs_currency=\(currency)&days=\(days)")
                guard !Task.isCancelled, fresh.prices.count > 1,
                      fresh.prices.allSatisfy({ $0.count == 2 && $0[1] > 0 }) else { continue }
                curves[key] = fresh
                defaults.set(try JSONEncoder().encode(fresh), forKey: key)
            } catch { continue }
        }
    }
}
