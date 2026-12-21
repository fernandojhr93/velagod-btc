import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fuentes de respaldo gratuitas y sin clave, solo para cuando Yahoo Finance no responde.
///
/// - DXY: se calcula con la fórmula oficial del índice a partir de los tipos de referencia del BCE
///   (api.frankfurter.dev). Frente a Yahoo se desvía de media un 0,24 % (máximo 1,6 %) en cierres semanales.
/// - BTC: velas diarias de Coinbase Exchange (api.exchange.coinbase.com); el último cierre de cada
///   semana es el del domingo en UTC, igual que en Yahoo.
enum AlternativeSources {
    /// DXY = 50,14348112 × EURUSD^−0,576 × USDJPY^0,136 × GBPUSD^−0,119 × USDCAD^0,091 × USDSEK^0,042 × USDCHF^0,036
    static func dollarIndex(usdTo r: [String: Double]) -> Double? {
        guard let eur = r["EUR"], let jpy = r["JPY"], let gbp = r["GBP"], let cad = r["CAD"],
              let sek = r["SEK"], let chf = r["CHF"], eur > 0, jpy > 0, gbp > 0, cad > 0, sek > 0, chf > 0 else { return nil }
        let eurusd = 1 / eur
        let gbpusd = 1 / gbp
        return 50.14348112
            * pow(eurusd, -0.576) * pow(jpy, 0.136) * pow(gbpusd, -0.119)
            * pow(cad, 0.091) * pow(sek, 0.042) * pow(chf, 0.036)
    }

    // MARK: Frankfurter (BCE)

    static func frankfurterURL(from: Date) -> URL {
        URL(string: "https://api.frankfurter.dev/v1/\(isoDay(from))..?from=USD&to=EUR,JPY,GBP,CAD,SEK,CHF")!
    }

    /// Serie diaria del DXY sintético.
    static func parseFrankfurter(_ data: Data) throws -> [PricePoint] {
        struct Response: Decodable { let rates: [String: [String: Double]] }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw MarketDataError.format("BCE (Frankfurter)")
        }
        let points = decoded.rates.compactMap { day, rates -> PricePoint? in
            guard let d = DayParser.date(day), let v = dollarIndex(usdTo: rates) else { return nil }
            return PricePoint(date: d, close: v)
        }
        guard !points.isEmpty else { throw MarketDataError.empty("el DXY del BCE") }
        return points.sorted { $0.date < $1.date }
    }

    static func fetchDXY(from: Date) async throws -> [PricePoint] {
        try parseFrankfurter(try await HTTP.get(frankfurterURL(from: from), source: "BCE (Frankfurter)"))
    }

    // MARK: Coinbase

    /// Coinbase devuelve como mucho 300 velas por petición: [tiempo, mínimo, máximo, apertura, cierre, volumen].
    static let coinbasePageDays = 300
    static let coinbaseStart = DayParser.date("2015-07-20")!

    static func coinbaseURL(start: Date, end: Date) -> URL {
        URL(string: "https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=86400&start=\(isoDay(start))T00:00:00Z&end=\(isoDay(end))T00:00:00Z")!
    }

    static func parseCoinbase(_ data: Data) throws -> [PricePoint] {
        guard let rows = try? JSONDecoder().decode([[Double]].self, from: data) else {
            throw MarketDataError.format("Coinbase")
        }
        return rows.compactMap { r in
            guard r.count >= 5, r[4] > 0 else { return nil }
            return PricePoint(date: Date(timeIntervalSince1970: r[0]), close: r[4])
        }
        .sorted { $0.date < $1.date }
    }

    static func fetchBTC(from: Date, now: Date = Date()) async throws -> [PricePoint] {
        var out: [PricePoint] = []
        var start = max(from, coinbaseStart)
        let step = Double(coinbasePageDays - 1) * 86_400
        while start < now {
            try Task.checkCancellation()
            let end = min(start.addingTimeInterval(step), now.addingTimeInterval(86_400))
            out += try parseCoinbase(try await HTTP.get(coinbaseURL(start: start, end: end), source: "Coinbase"))
            start = end.addingTimeInterval(86_400)
        }
        guard !out.isEmpty else { throw MarketDataError.empty("Bitcoin en Coinbase") }
        return out.sorted { $0.date < $1.date }
    }

    private static func isoDay(_ d: Date) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let p = c.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 1970, p.month ?? 1, p.day ?? 1)
    }
}
