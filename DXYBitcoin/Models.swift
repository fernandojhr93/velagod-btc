import Foundation

/// Cierre de una vela (semanal o diaria) de un activo.
struct PricePoint: Codable, Hashable {
    let date: Date
    let close: Double
}

/// Semana con ambos activos alineados.
struct WeekRow: Hashable {
    let date: Date
    let dxy: Double
    let btc: Double
    /// Liquidez neta de la Fed en miles de millones de USD (balance menos TGA menos repos inversos), si hay datos.
    var liquidity: Double? = nil
}

/// De dónde salen los datos de una serie.
enum DataSource: String, Codable, Hashable {
    /// Yahoo Finance (DX-Y.NYB y BTC-USD): la fuente principal.
    case yahoo
    /// Fuentes de respaldo: DXY calculado con los tipos del BCE (Frankfurter) y BTC de Coinbase.
    case alternative
}

/// Régimen del dólar, igual que las bandas del gráfico de referencia.
enum Regime: String {
    case normal
    case dollarUpBTCDown   // banda roja: el dólar sube fuerte y BTC cae
    case dollarUpBTCUp     // banda gris: el dólar sube fuerte y BTC sube
}

/// Estado del dólar desde el punto de vista de la señal.
enum DollarState: String, Codable {
    case squeezing          // el DXY aprieta: sube fuerte y no gira
    case firm               // DXY firme, por encima de su media y subiendo
    case neutral            // sin presión clara
    case turning            // DXY gira a la baja sin rally previo
    case turningAfterRally  // DXY gira tras un rally fuerte: el patrón buscado

    var title: String {
        switch self {
        case .squeezing: return "El dólar aprieta"
        case .firm: return "Dólar firme"
        case .neutral: return "Dólar neutral"
        case .turning: return "El dólar gira a la baja"
        case .turningAfterRally: return "Giro del dólar tras rally fuerte"
        }
    }
}

/// Desglose de la puntuación de compra (0 a 100).
struct ScoreComponents: Hashable {
    var dollarTurn: Double   // 0...35
    var drawdown: Double     // 0...30
    var valuation: Double    // 0...20
    var momentum: Double     // 0...15
    var dollarState: DollarState

    var total: Double { dollarTurn + drawdown + valuation + momentum }

    static let maxDollarTurn = 35.0
    static let maxDrawdown = 30.0
    static let maxValuation = 20.0
    static let maxMomentum = 15.0
}

struct AnalysisRow: Identifiable, Hashable {
    var id: Date { date }
    let date: Date
    let dxy: Double
    let btc: Double
    let dxyChange26w: Double?
    let btcChange26w: Double?
    let dxySMA13: Double?
    let dxySMA13Falling: Bool
    let dxyPeak52w: Double?
    let recentDollarRally: Bool
    let btcATH: Double
    let btcDrawdown: Double
    let btcLongSMA: Double?     // media 200 semanas (o la disponible si hay menos historia)
    let regime: Regime
    let components: ScoreComponents?
    /// Liquidez neta de la Fed (miles de millones de USD) y su variación en 13 semanas.
    let netLiquidity: Double?
    let liquidityChange13w: Double?
    let btcSMA20: Double?
    /// Datos fijos de la semana para recalcular la puntuación de venta a otro precio.
    let sellContext: SellContext?
    let sell: SellComponents?
    /// La semana todavía no ha cerrado: sus cierres pueden cambiar hasta el domingo.
    let isPartial: Bool

    var score: Double? { components?.total }
    var sellScore: Double? { sell?.total }
}

struct RegimeSegment: Identifiable, Hashable {
    var id: Date { start }
    let start: Date
    let end: Date
    let regime: Regime
}

/// Lo que pasó con BTC en las 52 semanas siguientes a una señal.
struct ForwardStats: Hashable {
    let return26w: Double?
    let return52w: Double?
    /// Mínimo y máximo de los cierres semanales posteriores (hasta 52 semanas o hasta hoy).
    let minPriceNext52w: Double?
    let maxPriceNext52w: Double?
    /// Ya han pasado las 52 semanas: el mínimo y el máximo son definitivos.
    let windowComplete: Bool
}

struct BuySignal: Identifiable, Hashable {
    var id: Date { date }
    let date: Date
    let btcPrice: Double
    let dxy: Double
    let score: Double
    let forward: ForwardStats
    /// Señal de la semana en curso: puede desaparecer si la puntuación baja antes del cierre.
    let provisional: Bool

    var return26w: Double? { forward.return26w }
    var return52w: Double? { forward.return52w }
    /// Peor caída tras la señal (0 o negativa). Si el precio nunca bajó del de la señal, es 0.
    var worstDrawdown: Double? { forward.minPriceNext52w.map { min(0, $0 / btcPrice - 1) } }
}

/// Señal histórica de venta: primera semana en que la puntuación de venta supera el umbral.
struct SellSignal: Identifiable, Hashable {
    var id: Date { date }
    let date: Date
    let btcPrice: Double
    let dxy: Double
    let score: Double
    let forward: ForwardStats
    let provisional: Bool

    var return26w: Double? { forward.return26w }
    var return52w: Double? { forward.return52w }
    /// Caída que se evitaba vendiendo (0 o negativa).
    var avoidedDrop: Double? { forward.minPriceNext52w.map { min(0, $0 / btcPrice - 1) } }
    /// Subida que se dejaba por el camino (0 o positiva).
    var missedGain: Double? { forward.maxPriceNext52w.map { max(0, $0 / btcPrice - 1) } }
}

struct AnalysisResult {
    let rows: [AnalysisRow]
    let segments: [RegimeSegment]
    let signals: [BuySignal]
    let sellSignals: [SellSignal]
    let correlation52w: Double?
    let params: EngineParams

    var latest: AnalysisRow? { rows.last(where: { $0.components != nil }) }
    /// Hay datos de liquidez de la Fed en la última semana.
    var hasLiquidity: Bool { latest?.liquidityChange13w != nil }
}

struct EngineParams: Equatable, Codable {
    /// Subida del DXY en 26 semanas para considerar "dólar sube fuerte".
    var strongDollarThreshold: Double = 0.04
    /// Puntuación a partir de la cual se considera zona de compra.
    var buyThreshold: Double = 60
    /// Puntuación de venta a partir de la cual se considera zona de venta.
    var sellThreshold: Double = 60

    private static let key = "engineParams"

    init() {}

    init(strongDollarThreshold: Double = 0.04, buyThreshold: Double = 60, sellThreshold: Double = 60) {
        self.strongDollarThreshold = strongDollarThreshold
        self.buyThreshold = buyThreshold
        self.sellThreshold = sellThreshold
    }

    // Decodificación tolerante: los ajustes guardados por versiones anteriores no tienen sellThreshold.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        strongDollarThreshold = try c.decodeIfPresent(Double.self, forKey: .strongDollarThreshold) ?? 0.04
        buyThreshold = try c.decodeIfPresent(Double.self, forKey: .buyThreshold) ?? 60
        sellThreshold = try c.decodeIfPresent(Double.self, forKey: .sellThreshold) ?? 60
    }

    static func stored(_ defaults: UserDefaults = .standard) -> EngineParams {
        guard let data = defaults.data(forKey: key),
              let p = try? JSONDecoder().decode(EngineParams.self, from: data) else { return EngineParams() }
        return p
    }

    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
