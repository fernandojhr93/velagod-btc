import Foundation

/// Respuesta directa a "¿vendo o mantengo?", derivada de la puntuación de venta.
enum SellCall: String, Codable, CaseIterable {
    case sell, sellGradually, watch, hold

    init(score: Double, sellThreshold: Double) {
        if score >= sellThreshold + 10 { self = .sell }
        else if score >= sellThreshold { self = .sellGradually }
        else if score >= sellThreshold - 10 { self = .watch }
        else { self = .hold }
    }

    /// Mayor es más urgente vender.
    var rank: Int {
        switch self {
        case .hold: return 0
        case .watch: return 1
        case .sellGradually: return 2
        case .sell: return 3
        }
    }

    var isSell: Bool { rank >= SellCall.sellGradually.rank }

    var headline: String {
        switch self {
        case .sell: return "Vende"
        case .sellGradually: return "Vende por tramos"
        case .watch: return "Vigila, se acerca"
        case .hold: return "Mantén"
        }
    }

    var oneLiner: String {
        switch self {
        case .sell:
            return "BTC está caro y eufórico y la liquidez se retira: la combinación de los techos de ciclo. Recoge beneficios con decisión."
        case .sellGradually:
            return "Zona de venta. Recoge beneficios por tramos, sin vender todo de golpe."
        case .watch:
            return "Aún no es momento de vender, pero se acerca. Ten preparados los precios de venta."
        case .hold:
            return "No hay señal de techo según el modelo. Mantén tus posiciones."
        }
    }

    var icon: String {
        switch self {
        case .sell: return "arrow.down.forward.circle.fill"
        case .sellGradually: return "chart.line.downtrend.xyaxis"
        case .watch: return "eye.fill"
        case .hold: return "lock.shield.fill"
        }
    }
}

/// Un tramo del plan de venta escalonado.
struct SellTranche: Identifiable {
    var id: Int { index }
    let index: Int
    let share: Double       // fracción de la posición que se vende en el tramo
    let score: Double       // puntuación de venta que activa el tramo
    let target: SellTarget
}

/// Todo lo que la pestaña "¿Vendo?" y los avisos necesitan saber.
struct SellDecision {
    let call: SellCall
    let score: Double
    let threshold: Double
    let price: Double
    let pillars: [Pillar]
    let tranches: [SellTranche]
    let triggers: [Trigger]
    let nextStep: String
    let date: Date
    let usesLiquidity: Bool
    /// Precio que rompería la media de 20 semanas: el aviso de que la tendencia se gira.
    let trendStop: Double?
    /// La semana todavía no ha cerrado: el veredicto puede cambiar hasta el domingo.
    let isProvisional: Bool

    var displayScore: Int { ScoreText.display(score) }

    /// Precio de venta recomendado: el del primer tramo que falta por activar.
    var recommendedPrice: Double? {
        tranches.first(where: { $0.target != .reached })?.target.price
    }

    init?(result: AnalysisResult) {
        guard let row = result.latest, let sell = row.sell, let ctx = row.sellContext,
              let comps = row.components else { return nil }
        let th = result.params.sellThreshold
        let total = sell.total
        let c = SellCall(score: total, sellThreshold: th)
        let levels: [(share: Double, score: Double)] = [(0.25, th), (0.25, th + 10), (0.25, th + 20)]
        var plan: [SellTranche] = []
        for (i, level) in levels.enumerated() {
            plan.append(SellTranche(index: i + 1, share: level.share, score: level.score,
                                    target: SellEngine.price(forScore: level.score, ctx: ctx, current: row.btc)))
        }

        score = total
        threshold = th
        price = row.btc
        call = c
        date = row.date
        usesLiquidity = row.liquidityChange13w != nil
        trendStop = row.btcSMA20
        isProvisional = row.isPartial
        tranches = plan
        pillars = SellDecision.pillars(row: row, sell: sell, state: comps.dollarState)
        triggers = SellDecision.triggers(row: row, state: comps.dollarState)
        nextStep = SellDecision.nextStep(call: c, score: total, threshold: th,
                                         tranches: plan, row: row, sell: sell)
    }

    // MARK: - Pilares

    private static func pillars(row: AnalysisRow, sell: SellComponents, state: DollarState) -> [Pillar] {
        var out: [Pillar] = []

        // En "¿Vendo?" un pilar en verde significa "empuja a vender".
        let dollar: (String, PillarStatus) = {
            switch state {
            case .squeezing: return ("El dólar sube con fuerza: la liquidez global se encoge. Es el viento en contra que precede a las caídas de BTC.", .good)
            case .firm: return ("El dólar está firme y por encima de su media. Empieza a drenar liquidez.", .partial)
            case .neutral: return ("El dólar no marca dirección. Ni empuja ni frena.", .partial)
            case .turning, .turningAfterRally: return ("El dólar baja: la liquidez acompaña a BTC. No hay presión de venta por este lado.", .bad)
            }
        }()
        out.append(Pillar(title: "El dólar (DXY)", detail: dollar.0, status: dollar.1))

        if let l = row.liquidityChange13w, let net = row.netLiquidity {
            let text = "Liquidez neta de la Fed: \(Fmt.trillions(net)) (\(Fmt.pct(l)) en 13 semanas)."
            if l <= -0.02 {
                out.append(Pillar(title: "Liquidez", detail: text + " Se está retirando dinero del sistema.", status: .good))
            } else if l < 0.01 {
                out.append(Pillar(title: "Liquidez", detail: text + " Estancada: deja de empujar.", status: .partial))
            } else {
                out.append(Pillar(title: "Liquidez", detail: text + " Sigue entrando dinero: favorece a BTC.", status: .bad))
            }
        } else {
            out.append(Pillar(title: "Liquidez", detail: "Sin datos de la Fed ahora mismo: se usa solo el dólar como termómetro de liquidez.", status: .partial))
        }

        if let long = row.btcLongSMA {
            let ratio = row.btc / long
            let text = "Cotiza a \(Fmt.num(ratio))x su media de 200 semanas (\(Fmt.usd(long)))."
            let status: PillarStatus = ratio >= 2.5 ? .good : (ratio >= 1.8 ? .partial : .bad)
            let tail: String
            switch status {
            case .good: tail = " Zona de euforia: en los techos anteriores estuvo así o más."
            case .partial: tail = " Caro, pero aún sin exceso."
            case .bad: tail = " Lejos de los niveles de techo."
            }
            out.append(Pillar(title: "Valoración", detail: text + tail, status: status))
        }

        let up = row.btcChange26w ?? 0
        let dd = row.btcDrawdown
        let momentum = "BTC \(Fmt.pct(up)) en 26 semanas, \(dd < 0.005 ? "en máximos" : "\(Fmt.pct(-dd)) bajo su máximo")."
        let mStatus: PillarStatus = (up >= 0.6 && dd <= 0.1) ? .good : ((up >= 0.25 || dd <= 0.1) ? .partial : .bad)
        out.append(Pillar(title: "Euforia", detail: momentum, status: mStatus))
        return out
    }

    // MARK: - Gatillos

    private static func triggers(row: AnalysisRow, state: DollarState) -> [Trigger] {
        var list: [Trigger] = []
        if let long = row.btcLongSMA {
            let level = long * 2.5
            list.append(Trigger(
                title: "BTC a 2,5x o más su media de 200 semanas",
                detail: "Nivel: \(Fmt.usd(level)). Ahora \(Fmt.num(row.btc / long))x.",
                ok: row.btc >= level))
        }
        list.append(Trigger(
            title: "BTC a menos de un 10 % de su máximo",
            detail: "Máximo \(Fmt.usd(row.btcATH)); un 10 % por debajo: \(Fmt.usd(row.btcATH * 0.9)).",
            ok: row.btcDrawdown <= 0.10))
        list.append(Trigger(
            title: "Subida de más del 60 % en 26 semanas",
            detail: "Ahora \(Fmt.pct(row.btcChange26w)).",
            ok: (row.btcChange26w ?? 0) >= 0.6))
        list.append(Trigger(
            title: "El dólar sube o se mantiene firme",
            detail: state.title + (row.dxySMA13.map { ". Media de 13 semanas: \(Fmt.num($0))." } ?? "."),
            ok: state == .squeezing || state == .firm))
        if let l = row.liquidityChange13w {
            list.append(Trigger(
                title: "La liquidez neta de la Fed cae",
                detail: "\(Fmt.pct(l)) en 13 semanas.",
                ok: l < 0))
        }
        if let sma20 = row.btcSMA20 {
            let below = row.btc < sma20
            list.append(Trigger(
                title: "BTC pierde su media de 20 semanas",
                detail: below
                    ? "Cierra por debajo de \(Fmt.usd(sma20)): la tendencia se gira."
                    : "Confirmaría el giro un cierre semanal por debajo de \(Fmt.usd(sma20)).",
                ok: below))
        }
        return list
    }

    // MARK: - Qué hacer

    private static func nextStep(call: SellCall, score: Double, threshold: Double,
                                 tranches: [SellTranche], row: AnalysisRow, sell: SellComponents) -> String {
        let pending = tranches.first(where: { $0.target != .reached })
        switch call {
        case .sell, .sellGradually:
            var s = "Vende ya el \(tranchesDoneShare(tranches)) de tu posición en tramos."
            if let p = pending, let price = p.target.price {
                s += " Siguiente tramo a \(Fmt.usd(price))."
            }
            if let sma20 = row.btcSMA20 {
                s += " Si BTC cierra una semana por debajo de \(Fmt.usd(sma20)) (media de 20 semanas), vende el siguiente tramo sin esperar al precio."
            }
            return s
        case .watch, .hold:
            var s = ScoreText.missingSentence(score: score, threshold: threshold, zone: "venta")
            if let p = pending, let price = p.target.price {
                s += " Con el dólar y la liquidez como ahora, el primer tramo de venta llegaría hacia \(Fmt.usd(price)) (\(Fmt.pct(price / row.btc - 1)))."
            } else if pending?.target == .unreachable {
                s += " Con la liquidez actual no hay precio razonable de venta: la señal llegaría antes por un cambio de liquidez (dólar al alza o la Fed drenando) que por el precio."
            }
            return s
        }
    }

    private static func tranchesDoneShare(_ t: [SellTranche]) -> String {
        let done = t.filter { $0.target == .reached }.map(\.share).reduce(0, +)
        return Fmt.pct(max(0.25, done), signed: false)
    }
}
