import Foundation

/// Caché en disco para que la app funcione sin conexión. Vive en Application Support
/// (iOS no la borra para liberar espacio, a diferencia de Caches).
enum MarketCache {
    struct Payload: Codable, Equatable {
        let dxy: [PricePoint]
        let btc: [PricePoint]
        /// Liquidez neta de la Fed (semanal, miles de millones de USD). Opcional: si FRED falla, la app sigue.
        var liquidity: [PricePoint]? = nil
        let fetchedAt: Date
        /// Fuente de cada serie en la última descarga (nil en cachés de versiones anteriores: Yahoo).
        var dxySource: DataSource? = nil
        var btcSource: DataSource? = nil

        var usesAlternativeSource: Bool { dxySource == .alternative || btcSource == .alternative }
    }

    static let fileName = "market-weekly.json"

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    private static var url: URL { directory.appendingPathComponent(fileName) }
    /// Ubicación de versiones anteriores, que se migra la primera vez.
    private static var legacyURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(fileName)
    }

    static func load() -> Payload? {
        if let p = read(url) { return p }
        guard let legacy = read(legacyURL) else { return nil }
        save(legacy)
        try? FileManager.default.removeItem(at: legacyURL)
        return legacy
    }

    static func save(_ payload: Payload) {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private static func read(_ u: URL) -> Payload? {
        guard let data = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }
}

/// Descarga completa (DXY, BTC y liquidez), con comprobaciones y fuentes de respaldo.
/// Se usa igual en primer plano y en segundo plano.
struct MarketUpdater {
    var yahoo: @Sendable (String) async throws -> [PricePoint]
    var alternativeDXY: @Sendable (Date) async throws -> [PricePoint]
    var alternativeBTC: @Sendable (Date) async throws -> [PricePoint]
    var liquidity: @Sendable () async throws -> [PricePoint]
    var now: @Sendable () -> Date = { Date() }

    static let live = MarketUpdater(
        yahoo: { try await YahooFinanceService().fetchWeekly(symbol: $0) },
        alternativeDXY: { try await AlternativeSources.fetchDXY(from: $0) },
        alternativeBTC: { try await AlternativeSources.fetchBTC(from: $0) },
        liquidity: { try await FredLiquidityService().fetchNetLiquidity() }
    )

    /// Descarga, valida y devuelve el nuevo contenido de la caché. No escribe en disco.
    /// Lanza el error de Yahoo si ni Yahoo ni la fuente de respaldo dan datos válidos.
    func fetch(previous: MarketCache.Payload?) async throws -> MarketCache.Payload {
        let date = now()
        async let d = series(symbol: YahooFinanceService.dxySymbol, rules: SeriesValidator.dxy,
                             cached: previous?.dxy, fallback: alternativeDXY, fullHistoryFrom: DayParser.date("2013-01-01")!, now: date)
        async let b = series(symbol: YahooFinanceService.btcSymbol, rules: SeriesValidator.btc,
                             cached: previous?.btc, fallback: alternativeBTC, fullHistoryFrom: AlternativeSources.coinbaseStart, now: date)
        async let l: [PricePoint]? = try? liquidity()
        let (dxy, btc) = try await (d, b)
        // La liquidez no es imprescindible: si FRED falla se reutiliza la guardada.
        let liq = await l ?? previous?.liquidity
        return MarketCache.Payload(dxy: dxy.points, btc: btc.points, liquidity: liq, fetchedAt: date,
                                   dxySource: dxy.source, btcSource: btc.source)
    }

    private func series(symbol: String, rules: SeriesValidator.Rules, cached: [PricePoint]?,
                        fallback: @Sendable (Date) async throws -> [PricePoint], fullHistoryFrom: Date,
                        now: Date) async throws -> (points: [PricePoint], source: DataSource) {
        let primaryError: Error
        do {
            let fresh = try await yahoo(symbol)
            try SeriesValidator.validate(fresh, rules, now: now)
            return (fresh, .yahoo)
        } catch {
            if error is CancellationError { throw error }
            primaryError = error
        }
        // Respaldo: solo se añaden las semanas que faltan después de lo guardado.
        let base = cached ?? []
        let from = SeriesAligner.weekly(base).last.map { $0.date.addingTimeInterval(-7 * 86_400) } ?? fullHistoryFrom
        guard let extra = try? await fallback(from) else { throw primaryError }
        let merged = SeriesAligner.extend(base, with: extra)
        guard (try? SeriesValidator.validate(merged, rules, now: now)) != nil else { throw primaryError }
        return (merged, .alternative)
    }

    static func analyze(_ payload: MarketCache.Payload, params: EngineParams, now: Date = Date()) -> AnalysisResult {
        SignalEngine.analyze(SeriesAligner.align(dxy: payload.dxy, btc: payload.btc, liquidity: payload.liquidity),
                             params: params, now: now)
    }
}
