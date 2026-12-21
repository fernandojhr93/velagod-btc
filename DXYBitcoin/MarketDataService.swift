import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum MarketDataError: LocalizedError, Equatable {
    case http(source: String, status: Int)
    case format(String)
    case empty(String)
    case implausible(String)

    var errorDescription: String? {
        switch self {
        case .http(let source, let status):
            return status == 429
                ? "\(source) está limitando las descargas (HTTP 429). Se reintentará más tarde."
                : "\(source) no respondió bien (HTTP \(status))."
        case .format(let s): return "Formato inesperado en \(s). Puede que la fuente haya cambiado."
        case .empty(let s): return "Sin datos para \(s)."
        case .implausible(let s): return "Datos incompletos o desactualizados de \(s); se conservan los guardados."
        }
    }
}

/// Mensaje en español para cualquier error de descarga (los de URLSession ya vienen traducidos por iOS).
func spanishDescription(_ error: Error) -> String {
    if let e = error as? MarketDataError { return e.errorDescription ?? "Error de datos." }
    if error is DecodingError { return "Formato inesperado en la respuesta. Puede que la fuente haya cambiado." }
    if let e = error as? URLError {
        switch e.code {
        case .notConnectedToInternet, .networkConnectionLost: return "Sin conexión a Internet."
        case .timedOut: return "La descarga tardó demasiado."
        case .cancelled: return "Descarga cancelada."
        default: return "Error de red (\(e.code.rawValue))."
        }
    }
    return error.localizedDescription
}

/// Cabeceras comunes. Yahoo responde 429 a las peticiones sin un User-Agent de navegador.
enum HTTP {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"
    static let timeout: TimeInterval = 15

    static func get(_ url: URL, source: String, session: URLSession = .shared) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MarketDataError.format(source) }
        guard (200..<300).contains(http.statusCode) else {
            throw MarketDataError.http(source: source, status: http.statusCode)
        }
        return data
    }
}

// MARK: - Yahoo Finance

/// Descarga velas semanales del endpoint público de gráficos de Yahoo Finance.
struct YahooFinanceService {
    static let dxySymbol = "DX-Y.NYB"
    static let btcSymbol = "BTC-USD"

    private let hosts = ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]

    func fetchWeekly(symbol: String, now: Date = Date()) async throws -> [PricePoint] {
        var lastError: Error = MarketDataError.empty(symbol)
        for host in hosts {
            try Task.checkCancellation()
            do {
                let data = try await HTTP.get(Self.url(symbol: symbol, host: host, now: now), source: "Yahoo Finance")
                return try YahooChartParser.parse(data, symbol: symbol)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    static func url(symbol: String, host: String, now: Date) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/v8/finance/chart/\(symbol)"
        // Con range=max Yahoo ignora el intervalo y devuelve velas mensuales o trimestrales;
        // con un periodo explícito sí respeta las velas semanales.
        components.queryItems = [
            URLQueryItem(name: "period1", value: "0"),
            URLQueryItem(name: "period2", value: String(Int(now.timeIntervalSince1970))),
            URLQueryItem(name: "interval", value: "1wk"),
            URLQueryItem(name: "includePrePost", value: "false")
        ]
        return components.url!
    }
}

/// Lectura de la respuesta JSON de /v8/finance/chart.
enum YahooChartParser {
    static func parse(_ data: Data, symbol: String) throws -> [PricePoint] {
        let decoded: Response
        do {
            decoded = try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw MarketDataError.format("Yahoo Finance (\(symbol))")
        }
        if let err = decoded.chart.error, decoded.chart.result?.isEmpty ?? true {
            throw MarketDataError.format("Yahoo Finance (\(symbol)): \(err.description ?? err.code ?? "error")")
        }
        guard let result = decoded.chart.result?.first,
              let timestamps = result.timestamp,
              let closes = result.indicators?.quote?.first?.close else {
            throw MarketDataError.empty(symbol)
        }
        if let g = result.meta?.dataGranularity, g != "1wk" {
            throw MarketDataError.format("Yahoo Finance (\(symbol)): velas de \(g) en vez de semanales")
        }
        var points: [PricePoint] = []
        points.reserveCapacity(timestamps.count)
        for (i, ts) in timestamps.enumerated() where i < closes.count {
            if let c = closes[i], c > 0, c.isFinite {
                points.append(PricePoint(date: Date(timeIntervalSince1970: TimeInterval(ts)), close: c))
            }
        }
        guard !points.isEmpty else { throw MarketDataError.empty(symbol) }
        return points.sorted { $0.date < $1.date }
    }

    private struct Response: Decodable {
        struct Chart: Decodable {
            let result: [Result]?
            let error: APIError?
        }
        struct APIError: Decodable {
            let code: String?
            let description: String?
        }
        struct Meta: Decodable {
            let dataGranularity: String?
        }
        struct Result: Decodable {
            let meta: Meta?
            let timestamp: [Int]?
            let indicators: Indicators?
        }
        struct Indicators: Decodable {
            let quote: [Quote]?
        }
        struct Quote: Decodable {
            let close: [Double?]?
        }
        let chart: Chart
    }
}

// MARK: - FRED (liquidez de la Fed)

/// Liquidez neta de la Fed desde FRED (CSV público, sin clave):
/// balance de la Fed (WALCL) menos cuenta del Tesoro (WTREGEN) menos repos inversos (RRPONTSYD).
struct FredLiquidityService {
    static let balanceSheet = "WALCL"
    static let treasuryAccount = "WTREGEN"
    static let reverseRepo = "RRPONTSYD"

    func fetchNetLiquidity() async throws -> [PricePoint] {
        async let a = fetch(series: Self.balanceSheet)
        async let t = fetch(series: Self.treasuryAccount)
        async let r = fetch(series: Self.reverseRepo)
        let (walcl, tga, rrp) = try await (a, t, r)
        let liquidity = Self.netLiquidity(walcl: walcl, tga: tga, rrp: rrp)
        guard !liquidity.isEmpty else { throw MarketDataError.empty("liquidez de la Fed") }
        return liquidity
    }

    /// Une las tres series por semana: el balance manda y las otras dos se arrastran desde su último dato.
    static func netLiquidity(walcl: [PricePoint], tga: [PricePoint], rrp: [PricePoint]) -> [PricePoint] {
        let a = SeriesAligner.weekly(toBillions(walcl))
        let t = SeriesAligner.weekly(toBillions(tga))
        let r = SeriesAligner.weekly(toBillions(rrp))
        var ti = 0, ri = 0
        var lastT: Double?, lastR = 0.0
        var out: [PricePoint] = []
        for p in a {
            while ti < t.count && t[ti].date <= p.date { lastT = t[ti].close; ti += 1 }
            while ri < r.count && r[ri].date <= p.date { lastR = r[ri].close; ri += 1 }
            guard let tg = lastT else { continue }
            out.append(PricePoint(date: p.date, close: p.close - tg - lastR))
        }
        return out
    }

    /// FRED publica unas series en millones y otras en miles de millones. Ninguna de las tres
    /// ha superado 20.000 miles de millones, así que un máximo mayor indica que vienen en millones.
    static func toBillions(_ s: [PricePoint]) -> [PricePoint] {
        guard let mx = s.map(\.close).max(), mx > 20_000 else { return s }
        return s.map { PricePoint(date: $0.date, close: $0.close / 1_000) }
    }

    private func fetch(series: String) async throws -> [PricePoint] {
        var components = URLComponents(string: "https://fred.stlouisfed.org/graph/fredgraph.csv")!
        components.queryItems = [
            URLQueryItem(name: "id", value: series),
            URLQueryItem(name: "cosd", value: "2013-01-01")
        ]
        let data = try await HTTP.get(components.url!, source: "FRED")
        guard let text = String(data: data, encoding: .utf8) else { throw MarketDataError.format("FRED \(series)") }
        let points = Self.parseCSV(text)
        guard !points.isEmpty else { throw MarketDataError.empty("FRED \(series)") }
        return points
    }

    /// CSV "fecha,valor" con cabecera; los huecos vienen como "." o vacíos.
    static func parseCSV(_ text: String) -> [PricePoint] {
        var out: [PricePoint] = []
        for line in text.split(whereSeparator: \.isNewline).dropFirst() {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count >= 2,
                  let date = DayParser.date(parts[0].trimmingCharacters(in: .whitespaces)),
                  let value = Double(parts[1].trimmingCharacters(in: .whitespaces)) else { continue }
            out.append(PricePoint(date: date, close: value))
        }
        return out
    }
}

/// Fechas "aaaa-mm-dd" en UTC.
enum DayParser {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }
}

// MARK: - Series semanales

/// Une las series por semana ISO (UTC). Si hay varios datos en una semana se queda el último.
enum SeriesAligner {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func weekStart(_ d: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: d)?.start ?? d
    }

    private static func bucket(_ s: [PricePoint]) -> [Date: Double] {
        var map: [Date: Double] = [:]
        for p in s.sorted(by: { $0.date < $1.date }) { map[weekStart(p.date)] = p.close }
        return map
    }

    /// Una serie con un dato por semana (el último), fechado el lunes y ordenada.
    static func weekly(_ s: [PricePoint]) -> [PricePoint] {
        bucket(s).map { PricePoint(date: $0.key, close: $0.value) }.sorted { $0.date < $1.date }
    }

    /// La liquidez se arrastra desde su último dato, como mucho 3 semanas (la Fed publica con unos días de retraso).
    static func align(dxy: [PricePoint], btc: [PricePoint], liquidity: [PricePoint]? = nil) -> [WeekRow] {
        let d = bucket(dxy)
        let b = bucket(btc)
        let liq = weekly(liquidity ?? [])
        let maxLag: TimeInterval = 3 * 7 * 86_400
        var li = 0
        var last: PricePoint?
        return Set(d.keys).intersection(b.keys).sorted().map { week in
            while li < liq.count && liq[li].date <= week { last = liq[li]; li += 1 }
            let value = last.flatMap { week.timeIntervalSince($0.date) <= maxLag ? $0.close : nil }
            return WeekRow(date: week, dxy: d[week]!, btc: b[week]!, liquidity: value)
        }
    }

    /// Añade a `base` las semanas de `extra` desde la última semana de `base` (incluida, porque
    /// podía estar a medias). El histórico ya guardado no se reescribe.
    static func extend(_ base: [PricePoint], with extra: [PricePoint]) -> [PricePoint] {
        let baseWeekly = weekly(base)
        guard let lastWeek = baseWeekly.last?.date else { return weekly(extra) }
        let kept = baseWeekly.filter { $0.date < lastWeek }
        let added = weekly(extra).filter { $0.date >= lastWeek }
        guard !added.isEmpty else { return baseWeekly }
        return kept + added
    }
}

/// Comprobaciones antes de aceptar una descarga y sobrescribir la caché.
enum SeriesValidator {
    struct Rules {
        let name: String
        let minWeeks: Int
        let earliestStart: Date
        let maxAge: TimeInterval
        let range: ClosedRange<Double>
    }

    static let dxy = Rules(name: "el DXY", minWeeks: 400, earliestStart: DayParser.date("2014-09-15")!,
                           maxAge: 21 * 86_400, range: 50...200)
    static let btc = Rules(name: "Bitcoin", minWeeks: 400, earliestStart: DayParser.date("2015-08-01")!,
                           maxAge: 14 * 86_400, range: 50...10_000_000)

    /// Lanza `.implausible` si la serie es corta, empieza tarde, está desactualizada o tiene valores absurdos.
    static func validate(_ points: [PricePoint], _ rules: Rules, now: Date = Date()) throws {
        let weeks = SeriesAligner.weekly(points)
        guard weeks.count >= rules.minWeeks,
              let first = weeks.first, let last = weeks.last,
              first.date <= rules.earliestStart,
              now.timeIntervalSince(last.date) <= rules.maxAge,
              weeks.allSatisfy({ rules.range.contains($0.close) }) else {
            throw MarketDataError.implausible(rules.name)
        }
    }
}
