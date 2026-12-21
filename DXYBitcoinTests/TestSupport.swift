import Foundation
@testable import DXYBitcoin

/// Datos fijos descargados el 21 de diciembre de 2026 (Yahoo Finance, BCE y Coinbase).
enum Fixtures {
    private final class Token {}

    static func data(_ name: String) throws -> Data {
        let parts = name.split(separator: ".")
        if let url = Bundle(for: Token.self).url(forResource: String(parts[0]), withExtension: String(parts[1])) {
            return try Data(contentsOf: url)
        }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures").appendingPathComponent(name)
        return try Data(contentsOf: url)
    }

    /// Lunes 21 de diciembre de 2026, 16:00 UTC: la última vela de los datos fijos está en curso.
    static let now = DayParser.date("2026-12-21")!.addingTimeInterval(16 * 3600)

    static func yahooDXY() throws -> [PricePoint] {
        try YahooChartParser.parse(data("yahoo-dxy.json"), symbol: YahooFinanceService.dxySymbol)
    }

    static func yahooBTC() throws -> [PricePoint] {
        try YahooChartParser.parse(data("yahoo-btc.json"), symbol: YahooFinanceService.btcSymbol)
    }

    static func payload() throws -> MarketCache.Payload {
        MarketCache.Payload(dxy: try yahooDXY(), btc: try yahooBTC(), liquidity: nil, fetchedAt: now)
    }

    static func result(_ params: EngineParams = EngineParams()) throws -> AnalysisResult {
        MarketUpdater.analyze(try payload(), params: params, now: now)
    }
}

func day(_ s: String) -> Date { DayParser.date(s)! }

extension Array where Element == PricePoint {
    /// Serie semanal sintética que empieza el lunes 2 de enero de 2017.
    static func weekly(_ values: [Double], start: String = "2017-01-02") -> [PricePoint] {
        let s = day(start)
        return values.enumerated().map { PricePoint(date: s.addingTimeInterval(Double($0.offset) * 7 * 86_400), close: $0.element) }
    }
}
