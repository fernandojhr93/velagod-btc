import Foundation

/// Desglose de la puntuación de venta (0 a 100).
struct SellComponents: Hashable {
    var liquidity: Double    // 0...35: el dólar aprieta y la liquidez se retira
    var valuation: Double    // 0...30: BTC muy por encima de su media de 200 semanas
    var nearATH: Double      // 0...15: BTC en máximos o cerca
    var euphoria: Double     // 0...20: subida fuerte en 26 semanas

    var total: Double { liquidity + valuation + nearATH + euphoria }

    static let maxLiquidity = 35.0
    static let maxValuation = 30.0
    static let maxNearATH = 15.0
    static let maxEuphoria = 20.0
}

/// Datos de una semana que no dependen del precio de BTC de esa semana.
/// Permiten recalcular la puntuación de venta a cualquier precio (para el precio objetivo).
struct SellContext: Hashable {
    let liquidityPoints: Double
    let athBefore: Double          // máximo histórico sin contar la semana actual
    let btc26wAgo: Double
    let longSMASumExcl: Double     // suma de los cierres de la ventana de la media larga sin la semana actual
    let longSMAWindow: Int
}

/// Resultado de buscar el precio al que la puntuación de venta alcanza un nivel.
enum SellTarget: Hashable {
    case reached                   // ya se alcanza al precio actual
    case price(Double)
    case unreachable               // no se alcanza ni multiplicando el precio por 8

    var price: Double? {
        if case .price(let p) = self { return p }
        return nil
    }
}

/// Motor de venta: el espejo del de compra.
///
/// Idea: BTC sube cuando sobra liquidez (dólar débil, la Fed inyecta) y los techos llegan cuando,
/// con BTC ya caro y eufórico, la liquidez empieza a retirarse (el dólar sube, la Fed drena).
///
/// Puntuación de venta (0 a 100), con datos semanales:
///  1. Liquidez (35): estado del dólar (20) y variación en 13 semanas de la liquidez neta de la Fed (15).
///     Sin datos de la Fed, el dólar puntúa sobre 35.
///  2. Valoración (30): precio frente a la media de 200 semanas (1,5x: cero; 2,8x o más: completo).
///  3. Cerca de máximos (15): a un 5 % o menos del máximo, completo; a un 25 % o más, cero.
///  4. Euforia (20): subida en 26 semanas (20 %: cero; 100 % o más: completo).
enum SellEngine {
    static let dollarMax = 20.0
    static let netLiquidityMax = 15.0
    static let liquidityWindow = 13
    static let valuationLow = 1.5, valuationHigh = 2.8
    static let athFull = 0.05, athZero = 0.25
    static let euphoriaLow = 0.20, euphoriaHigh = 1.0
    /// Multiplicador máximo del precio actual en la búsqueda del precio objetivo.
    static let searchCeiling = 8.0

    static func dollarPoints(_ state: DollarState) -> Double {
        switch state {
        case .squeezing: return 20
        case .firm: return 14
        case .neutral: return 7
        case .turning, .turningAfterRally: return 0
        }
    }

    /// Liquidez neta: una caída del 5 % o más en 13 semanas puntúa completo; una subida del 2 % o más, cero.
    static func netLiquidityPoints(change13w: Double) -> Double {
        SignalEngine.clamp((0.02 - change13w) / 0.07) * netLiquidityMax
    }

    static func liquidityPoints(state: DollarState, liquidityChange: Double?) -> Double {
        let dollar = dollarPoints(state)
        guard let l = liquidityChange else { return dollar * SellComponents.maxLiquidity / dollarMax }
        return dollar + netLiquidityPoints(change13w: l)
    }

    static func components(price: Double, ctx: SellContext) -> SellComponents {
        let sma = (ctx.longSMASumExcl + price) / Double(ctx.longSMAWindow)
        let ratio = sma > 0 ? price / sma : 0
        let ath = max(ctx.athBefore, price)
        let drawdown = ath > 0 ? 1 - price / ath : 0
        let change = ctx.btc26wAgo > 0 ? price / ctx.btc26wAgo - 1 : 0
        let clamp = SignalEngine.clamp
        return SellComponents(
            liquidity: ctx.liquidityPoints,
            valuation: clamp((ratio - valuationLow) / (valuationHigh - valuationLow)) * SellComponents.maxValuation,
            nearATH: clamp((athZero - drawdown) / (athZero - athFull)) * SellComponents.maxNearATH,
            euphoria: clamp((change - euphoriaLow) / (euphoriaHigh - euphoriaLow)) * SellComponents.maxEuphoria
        )
    }

    /// Precio de BTC al que la puntuación de venta llegaría a `score`, con el dólar y la liquidez como ahora.
    /// La puntuación solo crece con el precio, así que basta una búsqueda binaria.
    static func price(forScore score: Double, ctx: SellContext, current: Double) -> SellTarget {
        if components(price: current, ctx: ctx).total >= score { return .reached }
        var lo = current
        var hi = current * searchCeiling
        guard components(price: hi, ctx: ctx).total >= score else { return .unreachable }
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if components(price: mid, ctx: ctx).total >= score { hi = mid } else { lo = mid }
        }
        return .price(hi)
    }

    // MARK: - Señales históricas

    /// Misma regla que la compra: cruce del umbral con al menos 26 semanas entre señales.
    static func signals(from rows: [AnalysisRow], threshold: Double) -> [SellSignal] {
        SignalEngine.signalIndices(scores: rows.map(\.sellScore), threshold: threshold).map { i in
            let r = rows[i]
            return SellSignal(date: r.date, btcPrice: r.btc, dxy: r.dxy, score: r.sellScore ?? 0,
                              forward: SignalEngine.forwardStats(rows, from: i), provisional: r.isPartial)
        }
    }
}
