import Foundation

/// Tipos de aviso. Cada tipo se envía como mucho una vez cada 3 días.
enum NotificationEvent: String, Codable, CaseIterable {
    case enteredBuyZone, upgradedToBuy, approaching, dollarTurned, leftBuyZone
    case enteredSellZone, upgradedToSell, approachingSell, leftSellZone

    /// Pestaña que abre el aviso al tocarlo.
    var opensSellTab: Bool {
        switch self {
        case .enteredSellZone, .upgradedToSell, .approachingSell, .leftSellZone: return true
        default: return false
        }
    }
}

struct Notice: Equatable {
    let event: NotificationEvent
    let title: String
    let body: String
}

/// Lo último que se le ha contado al usuario. Se compara con esto, no con la última comprobación:
/// si un aviso se bloquea por el plazo de 3 días, el estado anunciado no cambia y el aviso llega
/// en cuanto acabe el plazo si la situación sigue igual. Así el último aviso nunca contradice a la app.
struct NotifierState: Codable, Equatable {
    var buyCall: BuyCall?
    var dollarState: DollarState?
    var sellCall: SellCall?
    var sent: [NotificationEvent: Date] = [:]
    var lastTitle: String?
    var lastDate: Date?
}

/// Reglas de los avisos (pura: se prueba sin notificaciones ni UserDefaults).
enum NotificationPolicy {
    static let cooldown: TimeInterval = 3 * 86_400
    /// Para salir de una zona la puntuación tiene que bajar 3 puntos del umbral; evita avisos de
    /// "entra" y "sale" alternos cuando la vela de la semana oscila alrededor del umbral.
    static let exitMargin = 3.0

    /// Veredicto de compra con el margen de salida aplicado respecto al último anunciado.
    static func buyCall(score: Double, threshold: Double, announced: BuyCall?) -> BuyCall {
        let raw = BuyCall(score: score, buyThreshold: threshold)
        if announced == .buy, raw == .buyGradually, score >= threshold + 10 - exitMargin { return .buy }
        if let announced, announced.isBuy, !raw.isBuy, score >= threshold - exitMargin { return .buyGradually }
        return raw
    }

    static func sellCall(score: Double, threshold: Double, announced: SellCall?) -> SellCall {
        let raw = SellCall(score: score, sellThreshold: threshold)
        if announced == .sell, raw == .sellGradually, score >= threshold + 10 - exitMargin { return .sell }
        if let announced, announced.isSell, !raw.isSell, score >= threshold - exitMargin { return .sellGradually }
        return raw
    }

    static func buyEvent(from previous: BuyCall, to current: BuyCall) -> NotificationEvent? {
        if current.isBuy && !previous.isBuy { return .enteredBuyZone }
        if current == .buy && previous == .buyGradually { return .upgradedToBuy }
        if !current.isBuy && previous.isBuy { return .leftBuyZone }
        if current == .waitClose && previous == .wait { return .approaching }
        return nil
    }

    static func sellEvent(from previous: SellCall, to current: SellCall) -> NotificationEvent? {
        if current.isSell && !previous.isSell { return .enteredSellZone }
        if current == .sell && previous == .sellGradually { return .upgradedToSell }
        if !current.isSell && previous.isSell { return .leftSellZone }
        if current == .watch && previous == .hold { return .approachingSell }
        return nil
    }

    static func recentlySent(_ e: NotificationEvent, state: NotifierState, now: Date) -> Bool {
        guard let d = state.sent[e] else { return false }
        return now.timeIntervalSince(d) < cooldown
    }

    /// Compara con lo anunciado y devuelve los avisos que hay que enviar, actualizando el estado.
    /// Sin permiso de avisos el estado se actualiza en silencio (no se acumulan avisos viejos).
    static func evaluate(_ result: AnalysisResult, state: inout NotifierState,
                         authorized: Bool, now: Date) -> [Notice] {
        var out: [Notice] = []
        if let decision = Decision(result: result), let row = result.latest {
            out += evaluateBuy(decision, row: row, state: &state, authorized: authorized, now: now)
        }
        if let decision = SellDecision(result: result), let row = result.latest {
            out += evaluateSell(decision, row: row, state: &state, authorized: authorized, now: now)
        }
        for n in out {
            state.sent[n.event] = now
            state.lastTitle = n.title
            state.lastDate = now
        }
        return out
    }

    /// Tras cambiar los ajustes se toma la situación actual como anunciada, sin avisar.
    static func rebaseline(_ result: AnalysisResult, state: inout NotifierState) {
        if let d = Decision(result: result) {
            state.buyCall = d.call
            state.dollarState = d.dollarState
        }
        if let s = SellDecision(result: result) { state.sellCall = s.call }
    }

    private static func evaluateBuy(_ decision: Decision, row: AnalysisRow, state: inout NotifierState,
                                    authorized: Bool, now: Date) -> [Notice] {
        let current = buyCall(score: decision.score, threshold: decision.threshold, announced: state.buyCall)
        let dollarNow = decision.dollarState
        guard let previous = state.buyCall, let previousDollar = state.dollarState else {
            // Primera ejecución: solo se guarda el estado.
            state.buyCall = current
            state.dollarState = dollarNow
            return []
        }

        let callEvent = buyEvent(from: previous, to: current)
        let dollarEvent: NotificationEvent? =
            (dollarNow == .turningAfterRally && previousDollar != .turningAfterRally) ? .dollarTurned : nil

        var out: [Notice] = []
        if let e = callEvent {
            if !authorized {
                state.buyCall = current
            } else if !recentlySent(e, state: state, now: now) {
                out.append(buyNotice(e, decision: decision, row: row, dollarAlsoTurned: dollarEvent != nil))
                state.buyCall = current
                if dollarEvent != nil { state.dollarState = dollarNow }
            }
            // Bloqueado por el plazo: se mantiene lo anunciado para reintentarlo más tarde.
        } else {
            state.buyCall = current
        }

        if let e = dollarEvent, state.dollarState != dollarNow {
            if !authorized {
                state.dollarState = dollarNow
            } else if out.isEmpty, !recentlySent(e, state: state, now: now) {
                out.append(buyNotice(e, decision: decision, row: row, dollarAlsoTurned: false))
                state.dollarState = dollarNow
            }
        } else if dollarEvent == nil {
            state.dollarState = dollarNow
        }
        return out
    }

    private static func evaluateSell(_ decision: SellDecision, row: AnalysisRow, state: inout NotifierState,
                                     authorized: Bool, now: Date) -> [Notice] {
        let current = sellCall(score: decision.score, threshold: decision.threshold, announced: state.sellCall)
        guard let previous = state.sellCall else {
            state.sellCall = current
            return []
        }
        guard let e = sellEvent(from: previous, to: current) else {
            state.sellCall = current
            return []
        }
        if !authorized {
            state.sellCall = current
            return []
        }
        guard !recentlySent(e, state: state, now: now) else { return [] }
        state.sellCall = current
        return [sellNotice(e, decision: decision, row: row)]
    }

    // MARK: - Textos

    static func market(_ row: AnalysisRow) -> String {
        "BTC \(Fmt.usd(row.btc)), DXY \(Fmt.num(row.dxy))."
    }

    static func buyNotice(_ e: NotificationEvent, decision: Decision, row: AnalysisRow, dollarAlsoTurned: Bool) -> Notice {
        let score = decision.displayScore
        let call = decision.call
        let extra = dollarAlsoTurned ? " Además, el dólar acaba de girar tras su rally." : ""
        switch e {
        case .enteredBuyZone, .upgradedToBuy:
            return Notice(event: e, title: "Momento de comprar: \(call.headline.lowercased())",
                          body: "\(call.oneLiner) Puntuación \(score)/100.\(extra) \(market(row))")
        case .approaching:
            return Notice(event: e, title: "BTC se acerca a la zona de compra",
                          body: "Puntuación \(score)/100; la compra empieza en \(Int(decision.threshold)).\(extra) \(market(row))")
        case .dollarTurned:
            return Notice(event: e, title: "El dólar gira tras su rally",
                          body: "Es la señal que suele preceder a los suelos de BTC. Veredicto: \(call.headline) (\(score)/100). \(market(row))")
        default:
            return Notice(event: .leftBuyZone, title: "Ya no es momento de comprar",
                          body: "Veredicto: \(call.headline) (\(score)/100).\(extra) \(market(row))")
        }
    }

    static func sellNotice(_ e: NotificationEvent, decision: SellDecision, row: AnalysisRow) -> Notice {
        let score = decision.displayScore
        let target = decision.recommendedPrice.map { " Siguiente precio de venta: \(Fmt.usd($0))." } ?? ""
        switch e {
        case .enteredSellZone, .upgradedToSell:
            return Notice(event: e, title: "Momento de vender: \(decision.call.headline.lowercased())",
                          body: "\(decision.call.oneLiner) Puntuación de venta \(score)/100.\(target) \(market(row))")
        case .approachingSell:
            return Notice(event: e, title: "BTC se acerca a la zona de venta",
                          body: "Puntuación de venta \(score)/100; la venta empieza en \(Int(decision.threshold)).\(target) \(market(row))")
        default:
            return Notice(event: .leftSellZone, title: "Ya no es momento de vender",
                          body: "Veredicto: \(decision.call.headline) (\(score)/100). \(market(row))")
        }
    }
}
