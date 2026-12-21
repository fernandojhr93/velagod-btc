import Foundation

/// Motor de señales basado en el patrón del gráfico de referencia:
/// los suelos de BTC llegan cuando el DXY termina un rally fuerte (banda roja) y gira a la baja.
///
/// Puntuación de compra (0 a 100), con datos semanales:
///  1. Giro del dólar (35): DXY bajo su media de 13 semanas, con esa media ya bajando,
///     y un rally fuerte del DXY en los últimos 9 meses. Más puntos cuanto más se aleja del máximo de 52 semanas.
///     Sin rally previo puntúa como mucho 15; neutral, 8; firme, 4; si el dólar aprieta, 0.
///  2. Caída de BTC desde máximos (30): 70 % o más de caída puntúa completo.
///  3. Valoración (20): precio de BTC frente a su media de 200 semanas (1x o menos puntúa completo, 2x o más, cero).
///  4. Castigo reciente (15): caída de BTC en 26 semanas (40 % o más puntúa completo).
///
/// Cada semana solo usa datos de esa semana y anteriores: no mira el futuro.
enum SignalEngine {
    static let changeWindow = 26      // ~6 meses
    static let smaWindow = 13         // ~3 meses
    static let slopeLag = 4           // pendiente de la media: comparación con hace 4 semanas
    static let peakWindow = 52        // máximo de 12 meses
    static let rallyLookback = 39     // rally fuerte en los últimos ~9 meses
    static let longSMAWindow = 200    // media de 200 semanas
    static let shortSMAWindow = 20    // media de 20 semanas (protección de la venta)
    static let minHistory = 52        // semanas mínimas para puntuar
    static let signalCooldown = 26    // semanas mínimas entre dos señales históricas
    /// La serie BTC-USD de Yahoo empieza en septiembre de 2014; se siembra el máximo
    /// previo (cierre semanal de diciembre de 2013, ~1.000 $) para no infravalorar la caída de 2015.
    static let seedATH = 1_000.0

    static let week: TimeInterval = 7 * 86_400

    static func analyze(_ input: [WeekRow], params: EngineParams, now: Date = Date()) -> AnalysisResult {
        let n = input.count
        let dxy = input.map(\.dxy)
        let btc = input.map(\.btc)
        let liq = input.map(\.liquidity)

        var rows: [AnalysisRow] = []
        rows.reserveCapacity(n)
        var strongDollar = Array(repeating: false, count: n)
        var ath = seedATH

        for i in 0..<n {
            let athBefore = ath
            ath = max(ath, btc[i])
            let drawdown = ath > 0 ? 1 - btc[i] / ath : 0

            let dxyChg: Double? = i >= changeWindow ? dxy[i] / dxy[i - changeWindow] - 1 : nil
            let btcChg: Double? = i >= changeWindow ? btc[i] / btc[i - changeWindow] - 1 : nil

            var regime = Regime.normal
            if let d = dxyChg, d >= params.strongDollarThreshold {
                strongDollar[i] = true
                regime = (btcChg ?? 0) < 0 ? .dollarUpBTCDown : .dollarUpBTCUp
            }

            let sma13 = mean(dxy, endingAt: i, window: smaWindow)
            let sma13Prev = i >= slopeLag ? mean(dxy, endingAt: i - slopeLag, window: smaWindow) : nil
            let falling: Bool = {
                guard let a = sma13, let b = sma13Prev else { return false }
                return a < b
            }()
            let peak52: Double? = i >= peakWindow - 1 ? dxy[(i - peakWindow + 1)...i].max() : nil
            let recentRally = strongDollar[max(0, i - rallyLookback)...i].contains(true)
            let longWindow = min(longSMAWindow, i + 1)
            let longSMA: Double? = i + 1 >= minHistory ? mean(btc, endingAt: i, window: longWindow) : nil

            let liqChange: Double? = {
                let w = SellEngine.liquidityWindow
                guard i >= w, let now = liq[i], let before = liq[i - w], before > 0 else { return nil }
                return now / before - 1
            }()
            let sma20 = mean(btc, endingAt: i, window: shortSMAWindow)

            var components: ScoreComponents?
            var sellContext: SellContext?
            var sell: SellComponents?
            if i >= minHistory, let sma13, let dxyChg, let btcChg, let peak52, let longSMA {
                let offPeak = max(0, 1 - dxy[i] / peak52)
                let below = dxy[i] < sma13

                let state: DollarState
                let turnScore: Double
                if below && falling {
                    if recentRally {
                        state = .turningAfterRally
                        turnScore = 20 + min(15, offPeak * 500)       // 3 % bajo el máximo: 35
                    } else {
                        state = .turning
                        turnScore = 10 + min(5, offPeak * 250)
                    }
                } else if dxyChg >= params.strongDollarThreshold {
                    state = .squeezing
                    turnScore = 0
                } else if !below && !falling {
                    state = .firm
                    turnScore = 4
                } else {
                    state = .neutral
                    turnScore = 8
                }

                let ddScore = clamp(drawdown / 0.70) * ScoreComponents.maxDrawdown
                let ratio = btc[i] / longSMA
                let valScore = clamp((2.0 - ratio) / 1.0) * ScoreComponents.maxValuation
                let momScore = clamp(-btcChg / 0.40) * ScoreComponents.maxMomentum

                components = ScoreComponents(
                    dollarTurn: turnScore,
                    drawdown: ddScore,
                    valuation: valScore,
                    momentum: momScore,
                    dollarState: state
                )

                let ctx = SellContext(
                    liquidityPoints: SellEngine.liquidityPoints(state: state, liquidityChange: liqChange),
                    athBefore: athBefore,
                    btc26wAgo: btc[i - changeWindow],
                    longSMASumExcl: btc[(i - longWindow + 1)..<i].reduce(0, +),
                    longSMAWindow: longWindow
                )
                sellContext = ctx
                sell = SellEngine.components(price: btc[i], ctx: ctx)
            }

            rows.append(AnalysisRow(
                date: input[i].date,
                dxy: dxy[i],
                btc: btc[i],
                dxyChange26w: dxyChg,
                btcChange26w: btcChg,
                dxySMA13: sma13,
                dxySMA13Falling: falling,
                dxyPeak52w: peak52,
                recentDollarRally: recentRally,
                btcATH: ath,
                btcDrawdown: drawdown,
                btcLongSMA: longSMA,
                regime: regime,
                components: components,
                netLiquidity: liq[i],
                liquidityChange13w: liqChange,
                btcSMA20: sma20,
                sellContext: sellContext,
                sell: sell,
                isPartial: input[i].date.addingTimeInterval(week) > now
            ))
        }

        return AnalysisResult(
            rows: rows,
            segments: segments(from: rows),
            signals: signals(from: rows, threshold: params.buyThreshold),
            sellSignals: SellEngine.signals(from: rows, threshold: params.sellThreshold),
            correlation52w: correlation(dxy: dxy, btc: btc, window: 52),
            params: params
        )
    }

    // MARK: - Señales históricas

    /// Índices de las señales: la puntuación cruza el umbral desde abajo (o empieza por encima)
    /// y han pasado al menos `cooldown` semanas desde la señal anterior. Si el cruce cae dentro
    /// del enfriamiento no hay señal hasta que la puntuación vuelva a bajar y a cruzar.
    static func signalIndices(scores: [Double?], threshold: Double, cooldown: Int = signalCooldown) -> [Int] {
        var out: [Int] = []
        var lastIndex: Int?
        var prevScore: Double?
        for (i, score) in scores.enumerated() {
            guard let s = score else { prevScore = nil; continue }
            let crossed = s >= threshold && (prevScore ?? 0) < threshold
            let rested = lastIndex.map { i - $0 >= cooldown } ?? true
            if crossed && rested {
                out.append(i)
                lastIndex = i
            }
            prevScore = s
        }
        return out
    }

    static func signals(from rows: [AnalysisRow], threshold: Double) -> [BuySignal] {
        signalIndices(scores: rows.map(\.score), threshold: threshold).map { i in
            let r = rows[i]
            return BuySignal(date: r.date, btcPrice: r.btc, dxy: r.dxy, score: r.score ?? 0,
                             forward: forwardStats(rows, from: i), provisional: r.isPartial)
        }
    }

    /// Rentabilidades a 26 y 52 semanas y extremos posteriores, buscados por fecha (no por posición),
    /// para que un hueco en los datos no desplace el resultado.
    static func forwardStats(_ rows: [AnalysisRow], from i: Int) -> ForwardStats {
        let start = rows[i]
        let later = rows[(i + 1)...]
        func row(weeksAfter w: Int) -> AnalysisRow? {
            let target = start.date.addingTimeInterval(Double(w) * week)
            // La primera semana en o después de la fecha objetivo, con una semana de tolerancia por si falta alguna.
            guard let r = later.first(where: { $0.date >= target.addingTimeInterval(-86_400) }),
                  r.date <= target.addingTimeInterval(week) else { return nil }
            return r
        }
        let end = start.date.addingTimeInterval(52 * week)
        let next = later.prefix { $0.date <= end.addingTimeInterval(86_400) }.map(\.btc)
        let lastDate = rows.last?.date ?? start.date
        return ForwardStats(
            return26w: row(weeksAfter: 26).map { $0.btc / start.btc - 1 },
            return52w: row(weeksAfter: 52).map { $0.btc / start.btc - 1 },
            minPriceNext52w: next.min(),
            maxPriceNext52w: next.max(),
            windowComplete: lastDate >= end.addingTimeInterval(-86_400)
        )
    }

    // MARK: - Bandas de régimen

    static func segments(from rows: [AnalysisRow]) -> [RegimeSegment] {
        var out: [RegimeSegment] = []
        var start: Date?
        var current = Regime.normal
        var last: Date?

        func close(_ endDate: Date) {
            if let s = start, current != .normal {
                out.append(RegimeSegment(start: s, end: endDate, regime: current))
            }
        }

        for r in rows {
            if r.regime != current {
                if let l = last { close(l.addingTimeInterval(week)) }
                start = r.date
                current = r.regime
            }
            last = r.date
        }
        if let l = last { close(l.addingTimeInterval(week)) }
        return out
    }

    // MARK: - Utilidades

    /// Correlación de los rendimientos logarítmicos semanales en la ventana final.
    static func correlation(dxy: [Double], btc: [Double], window: Int) -> Double? {
        let n = min(dxy.count, btc.count)
        guard n > window + 1 else { return nil }
        var x: [Double] = []
        var y: [Double] = []
        for i in (n - window)..<n {
            x.append(log(dxy[i] / dxy[i - 1]))
            y.append(log(btc[i] / btc[i - 1]))
        }
        let mx = x.reduce(0, +) / Double(x.count)
        let my = y.reduce(0, +) / Double(y.count)
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for k in 0..<x.count {
            sxy += (x[k] - mx) * (y[k] - my)
            sxx += (x[k] - mx) * (x[k] - mx)
            syy += (y[k] - my) * (y[k] - my)
        }
        guard sxx > 0, syy > 0 else { return nil }
        return sxy / (sxx * syy).squareRoot()
    }

    static func mean(_ v: [Double], endingAt i: Int, window: Int) -> Double? {
        guard window > 0, i >= window - 1, i < v.count else { return nil }
        return v[(i - window + 1)...i].reduce(0, +) / Double(window)
    }

    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
}
