import Foundation
import Testing
@testable import DXYBitcoin

@Suite("Lectura de Yahoo Finance y fuentes de respaldo")
struct YahooParserTests {
    @Test("Lee las velas semanales reales y descarta los cierres vacíos")
    func parseReal() throws {
        let dxy = try Fixtures.yahooDXY()
        let btc = try Fixtures.yahooBTC()
        #expect(btc.count == 641)
        #expect(btc.first?.date == Date(timeIntervalSince1970: 1_410_739_200))   // 15 sep 2014
        #expect(abs((btc.last?.close ?? 0) - 45_136.03) < 0.01)
        #expect(dxy.count > 700)
        #expect(dxy == dxy.sorted { $0.date < $1.date })
    }

    @Test("Formato distinto: velas mensuales en vez de semanales")
    func wrongGranularity() {
        let json = #"{"chart":{"result":[{"meta":{"dataGranularity":"1mo"},"timestamp":[1],"indicators":{"quote":[{"close":[1.0]}]}}],"error":null}"#
        #expect(throws: MarketDataError.self) { try YahooChartParser.parse(Data(json.utf8), symbol: "X") }
    }

    @Test("Error de la API, cuerpo vacío o HTML en lugar de JSON")
    func apiErrors() {
        let apiError = #"{"chart":{"result":null,"error":{"code":"Not Found","description":"No data found"}}}"#
        #expect(throws: MarketDataError.self) { try YahooChartParser.parse(Data(apiError.utf8), symbol: "X") }
        #expect(throws: MarketDataError.self) { try YahooChartParser.parse(Data(), symbol: "X") }
        #expect(throws: MarketDataError.self) { try YahooChartParser.parse(Data("<html>Too Many Requests</html>".utf8), symbol: "X") }
        let noQuotes = #"{"chart":{"result":[{"timestamp":[1,2],"indicators":{}}]}}"#
        #expect(throws: MarketDataError.self) { try YahooChartParser.parse(Data(noQuotes.utf8), symbol: "X") }
    }

    @Test("Nulos, ceros y vela duplicada de la semana en curso")
    func nullsAndDuplicates() throws {
        // Yahoo a veces repite la semana actual con la hora del último dato.
        let json = #"{"chart":{"result":[{"meta":{"dataGranularity":"1wk"},"timestamp":[1797638400,1798243200,1798848000,1798900000],"indicators":{"quote":[{"close":[100.5,null,0,101.2]}]}}]}}"#
        let points = try YahooChartParser.parse(Data(json.utf8), symbol: "X")
        #expect(points.map(\.close) == [100.5, 101.2])
        let weekly = SeriesAligner.weekly(points + [PricePoint(date: Date(timeIntervalSince1970: 1_798_848_000), close: 99)])
        #expect(weekly.count == 2)
    }

    @Test("Mensajes de error en español")
    func spanishErrors() {
        #expect(spanishDescription(MarketDataError.http(source: "Yahoo Finance", status: 429)).contains("limitando"))
        #expect(spanishDescription(URLError(.notConnectedToInternet)) == "Sin conexión a Internet.")
        struct Dummy: Decodable { let x: Int }
        let decoding = Result { try JSONDecoder().decode(Dummy.self, from: Data("{}".utf8)) }
        if case .failure(let e) = decoding { #expect(spanishDescription(e).hasPrefix("Formato inesperado")) }
    }
}

@Suite("Series, validación y respaldo")
struct SeriesTests {
    @Test("DXY sintético del BCE: fórmula oficial y cercano al de Yahoo")
    func syntheticDXY() throws {
        let fx = try AlternativeSources.parseFrankfurter(Fixtures.data("frankfurter.json"))
        #expect(fx.count == 399)
        let weekly = SeriesAligner.weekly(fx)
        let yahoo = Dictionary(uniqueKeysWithValues: SeriesAligner.weekly(try Fixtures.yahooDXY()).map { ($0.date, $0.close) })
        var errors: [Double] = []
        for w in weekly { if let y = yahoo[w.date] { errors.append(abs(w.close / y - 1)) } }
        #expect(errors.count > 70)
        #expect(errors.reduce(0, +) / Double(errors.count) < 0.005)
        #expect(errors.max()! < 0.02)
        #expect(AlternativeSources.dollarIndex(usdTo: ["EUR": 1, "JPY": 1, "GBP": 1, "CAD": 1, "SEK": 1, "CHF": 1]) != nil)
        #expect(AlternativeSources.dollarIndex(usdTo: ["EUR": 1]) == nil)
    }

    @Test("Coinbase: velas diarias, cierre semanal del domingo igual que Yahoo")
    func coinbase() throws {
        let daily = try AlternativeSources.parseCoinbase(Fixtures.data("coinbase.json"))
        #expect(daily.count == 203)
        let weekly = SeriesAligner.weekly(daily)
        let yahoo = Dictionary(uniqueKeysWithValues: SeriesAligner.weekly(try Fixtures.yahooBTC()).map { ($0.date, $0.close) })
        var matched = 0
        for w in weekly.dropLast() {   // la última semana de Coinbase está incompleta
            if let y = yahoo[w.date] { matched += 1; #expect(abs(w.close / y - 1) < 0.01) }
        }
        #expect(matched > 20)
    }

    @Test("Validación: rechaza series cortas, viejas o absurdas antes de tocar la caché")
    func validation() throws {
        let now = Fixtures.now
        try SeriesValidator.validate(try Fixtures.yahooBTC(), SeriesValidator.btc, now: now)
        try SeriesValidator.validate(try Fixtures.yahooDXY(), SeriesValidator.dxy, now: now)
        let short = Array(try Fixtures.yahooBTC().suffix(52))
        #expect(throws: MarketDataError.implausible("Bitcoin")) { try SeriesValidator.validate(short, SeriesValidator.btc, now: now) }
        #expect(throws: MarketDataError.self) {
            try SeriesValidator.validate(try Fixtures.yahooBTC(), SeriesValidator.btc, now: now.addingTimeInterval(60 * 86_400))
        }
        var broken = try Fixtures.yahooDXY()
        broken[broken.count - 3] = PricePoint(date: broken[broken.count - 3].date, close: 1_000)
        #expect(throws: MarketDataError.self) { try SeriesValidator.validate(broken, SeriesValidator.dxy, now: now) }
    }

    @Test("El respaldo solo añade semanas nuevas: no reescribe el histórico guardado")
    func extendKeepsHistory() {
        let base = [PricePoint].weekly([1, 2, 3, 4])
        let extra = [PricePoint].weekly([9, 9, 30, 40, 50], start: "2017-01-02")
        let merged = SeriesAligner.extend(base, with: extra)
        #expect(merged.map(\.close) == [1, 2, 3, 40, 50])
        #expect(SeriesAligner.extend([], with: extra).count == 5)
    }
}

@Suite("Actualizador: Yahoo, respaldo y caché")
struct MarketUpdaterTests {
    struct Failure: Error {}

    func updater(yahoo: @escaping @Sendable (String) async throws -> [PricePoint],
                 dxy: @escaping @Sendable (Date) async throws -> [PricePoint] = { _ in throw Failure() },
                 btc: @escaping @Sendable (Date) async throws -> [PricePoint] = { _ in throw Failure() }) -> MarketUpdater {
        MarketUpdater(yahoo: yahoo, alternativeDXY: dxy, alternativeBTC: btc,
                      liquidity: { throw Failure() }, now: { Fixtures.now })
    }

    @Test("Con Yahoo funcionando no se usa el respaldo")
    func yahooOK() async throws {
        let dxy = try Fixtures.yahooDXY(), btc = try Fixtures.yahooBTC()
        let u = updater(yahoo: { $0 == YahooFinanceService.dxySymbol ? dxy : btc })
        let p = try await u.fetch(previous: nil)
        #expect(p.dxySource == .yahoo && p.btcSource == .yahoo)
        #expect(!p.usesAlternativeSource)
        #expect(p.liquidity == nil)
    }

    @Test("Yahoo bloqueado (429): se completa lo guardado con el BCE y Coinbase")
    func fallback() async throws {
        let dxy = try Fixtures.yahooDXY(), btc = try Fixtures.yahooBTC()
        let cut = day("2026-11-01")
        let previous = MarketCache.Payload(dxy: dxy.filter { $0.date < cut }, btc: btc.filter { $0.date < cut },
                                           liquidity: [PricePoint].weekly([5_000]), fetchedAt: cut)
        let fx = try AlternativeSources.parseFrankfurter(Fixtures.data("frankfurter.json"))
        let cb = try AlternativeSources.parseCoinbase(Fixtures.data("coinbase.json"))
        let u = updater(yahoo: { _ in throw MarketDataError.http(source: "Yahoo Finance", status: 429) },
                        dxy: { from in fx.filter { $0.date >= from } },
                        btc: { from in cb.filter { $0.date >= from } })
        let p = try await u.fetch(previous: previous)
        #expect(p.dxySource == .alternative && p.btcSource == .alternative)
        #expect(SeriesAligner.weekly(p.btc).last?.date == day("2026-12-14"))
        // El histórico anterior al corte no cambia.
        let old = SeriesAligner.weekly(previous.btc).dropLast()
        #expect(Array(SeriesAligner.weekly(p.btc).prefix(old.count)) == Array(old))
        #expect(p.liquidity == previous.liquidity)   // FRED falló: se reutiliza la guardada
    }

    @Test("Si todo falla se lanza el error de Yahoo y no se inventan datos")
    func allFail() async {
        let u = updater(yahoo: { _ in throw MarketDataError.http(source: "Yahoo Finance", status: 429) })
        await #expect(throws: MarketDataError.http(source: "Yahoo Finance", status: 429)) {
            try await u.fetch(previous: nil)
        }
    }

    @Test("Respuesta de Yahoo recortada: se rechaza y se usa el respaldo sobre lo guardado")
    func truncatedYahoo() async throws {
        let dxy = try Fixtures.yahooDXY(), btc = try Fixtures.yahooBTC()
        let previous = MarketCache.Payload(dxy: dxy, btc: btc, fetchedAt: Fixtures.now)
        let u = updater(yahoo: { s in Array((s == YahooFinanceService.dxySymbol ? dxy : btc).suffix(10)) },
                        dxy: { _ in Array(dxy.suffix(2)) }, btc: { _ in Array(btc.suffix(2)) })
        let p = try await u.fetch(previous: previous)
        #expect(SeriesAligner.weekly(p.btc).count == 641)
        #expect(p.btcSource == .alternative)
    }

    @Test("Caché de versiones anteriores (sin fuente ni liquidez) se sigue leyendo")
    func legacyCacheDecodes() throws {
        let json = #"{"dxy":[{"date":700000000,"close":100}],"btc":[{"date":700000000,"close":20000}],"fetchedAt":700000000}"#
        let p = try JSONDecoder().decode(MarketCache.Payload.self, from: Data(json.utf8))
        #expect(p.dxySource == nil && p.liquidity == nil)
        #expect(!p.usesAlternativeSource)
    }
}
