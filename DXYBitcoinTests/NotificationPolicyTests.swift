import Foundation
import Testing
@testable import DXYBitcoin

/// Reglas de los avisos con una serie sintética que se puede mover a voluntad.
@Suite("Avisos: sin repeticiones y como mucho uno cada 3 días por tipo")
struct NotificationPolicyTests {
    /// Resultado cuya última semana tiene la puntuación de compra pedida.
    /// Se construye ajustando solo el último precio de BTC sobre los datos fijos de junio de 2022.
    static func result(buyScore target: Double) throws -> AnalysisResult {
        let p = try Fixtures.payload()
        let cut = day("2022-06-20")
        var btc = p.btc.filter { $0.date < cut }
        let dxy = p.dxy.filter { $0.date < cut }
        let lastDate = btc.last!.date
        // Búsqueda del precio que da la puntuación pedida (la puntuación baja al subir el precio).
        var lo = 1_000.0, hi = 200_000.0
        var best: AnalysisResult?
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            btc[btc.count - 1] = PricePoint(date: lastDate, close: mid)
            let r = MarketUpdater.analyze(MarketCache.Payload(dxy: dxy, btc: btc, fetchedAt: cut), params: EngineParams(), now: cut)
            best = r
            if (r.latest?.score ?? 0) > target { lo = mid } else { hi = mid }
        }
        return best!
    }

    let t0 = Fixtures.now
    func hours(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }

    @Test("Primera ejecución: solo guarda el estado")
    func firstRun() throws {
        var state = NotifierState()
        let n = NotificationPolicy.evaluate(try Self.result(buyScore: 65), state: &state, authorized: true, now: t0)
        #expect(n.isEmpty)
        #expect(state.buyCall == .buyGradually)
    }

    @Test("Entrar en zona de compra avisa una vez; repetir la comprobación no vuelve a avisar")
    func enterOnce() throws {
        var state = NotifierState(buyCall: .waitClose, dollarState: .squeezing, sellCall: .hold)
        let r = try Self.result(buyScore: 62)
        let first = NotificationPolicy.evaluate(r, state: &state, authorized: true, now: t0)
        #expect(first.map(\.event) == [.enteredBuyZone])
        #expect(first.first?.title == "Momento de comprar: compra poco a poco")
        let again = NotificationPolicy.evaluate(r, state: &state, authorized: true, now: hours(1))
        #expect(again.isEmpty)
    }

    @Test("Margen de salida: oscilar 1 o 2 puntos bajo el umbral no avisa de salida")
    func exitMargin() throws {
        var state = NotifierState(buyCall: .buyGradually, dollarState: .squeezing, sellCall: .hold)
        #expect(NotificationPolicy.evaluate(try Self.result(buyScore: 58), state: &state, authorized: true, now: t0).isEmpty)
        #expect(state.buyCall == .buyGradually)
        let out = NotificationPolicy.evaluate(try Self.result(buyScore: 56), state: &state, authorized: true, now: hours(1))
        #expect(out.map(\.event) == [.leftBuyZone])
    }

    @Test("Un aviso bloqueado por el plazo llega cuando acaba si la situación sigue igual")
    func blockedNoticeIsDeliveredLater() throws {
        // Lunes entra, martes sale, miércoles vuelve a entrar (bloqueado), jueves sigue dentro.
        var state = NotifierState(buyCall: .waitClose, dollarState: .squeezing, sellCall: .hold)
        let inZone = try Self.result(buyScore: 62)
        let outZone = try Self.result(buyScore: 52)
        #expect(NotificationPolicy.evaluate(inZone, state: &state, authorized: true, now: t0).map(\.event) == [.enteredBuyZone])
        #expect(NotificationPolicy.evaluate(outZone, state: &state, authorized: true, now: hours(24)).map(\.event) == [.leftBuyZone])
        #expect(NotificationPolicy.evaluate(inZone, state: &state, authorized: true, now: hours(48)).isEmpty)
        #expect(state.buyCall == .waitClose)   // lo anunciado sigue siendo "fuera"
        #expect(NotificationPolicy.evaluate(inZone, state: &state, authorized: true, now: hours(71)).isEmpty)
        let later = NotificationPolicy.evaluate(inZone, state: &state, authorized: true, now: hours(72.5))
        #expect(later.map(\.event) == [.enteredBuyZone])
        #expect(state.buyCall == .buyGradually)
    }

    @Test("Como mucho un aviso de cada tipo cada 3 días, aunque la puntuación oscile mucho")
    func cooldownPerType() throws {
        var state = NotifierState(buyCall: .wait, dollarState: .squeezing, sellCall: .hold)
        let scores = [62.0, 45, 62, 45, 62, 45, 62, 45, 62, 45]
        var sent: [(NotificationEvent, Date)] = []
        for (k, s) in scores.enumerated() {
            let now = hours(Double(k) * 6)
            for n in NotificationPolicy.evaluate(try Self.result(buyScore: s), state: &state, authorized: true, now: now) {
                sent.append((n.event, now))
            }
        }
        for e in NotificationEvent.allCases {
            let dates = sent.filter { $0.0 == e }.map(\.1)
            for (a, b) in zip(dates, dates.dropFirst()) { #expect(b.timeIntervalSince(a) >= NotificationPolicy.cooldown) }
        }
        #expect(sent.filter { $0.0 == .enteredBuyZone }.count == 1)
        #expect(sent.filter { $0.0 == .leftBuyZone }.count == 1)
    }

    @Test("Sin permiso no se acumulan avisos viejos")
    func unauthorized() throws {
        var state = NotifierState(buyCall: .wait, dollarState: .squeezing, sellCall: .hold)
        #expect(NotificationPolicy.evaluate(try Self.result(buyScore: 62), state: &state, authorized: false, now: t0).isEmpty)
        #expect(state.buyCall == .buyGradually)
        #expect(NotificationPolicy.evaluate(try Self.result(buyScore: 62), state: &state, authorized: true, now: hours(1)).isEmpty)
    }

    @Test("Cambiar los ajustes no dispara avisos")
    func rebaseline() throws {
        var state = NotifierState(buyCall: .waitClose, dollarState: .squeezing, sellCall: .hold)
        let lowered = MarketUpdater.analyze(try Fixtures.payload(), params: EngineParams(buyThreshold: 50), now: Fixtures.now)
        NotificationPolicy.rebaseline(lowered, state: &state)
        #expect(state.buyCall == .buyGradually)
        #expect(NotificationPolicy.evaluate(lowered, state: &state, authorized: true, now: t0).isEmpty)
    }

    @Test("Transiciones de compra y de venta")
    func transitions() {
        #expect(NotificationPolicy.buyEvent(from: .wait, to: .waitClose) == .approaching)
        #expect(NotificationPolicy.buyEvent(from: .waitClose, to: .wait) == nil)
        #expect(NotificationPolicy.buyEvent(from: .buyGradually, to: .buy) == .upgradedToBuy)
        #expect(NotificationPolicy.buyEvent(from: .buy, to: .buyGradually) == nil)
        #expect(NotificationPolicy.buyEvent(from: .wait, to: .buy) == .enteredBuyZone)
        #expect(NotificationPolicy.sellEvent(from: .hold, to: .watch) == .approachingSell)
        #expect(NotificationPolicy.sellEvent(from: .sellGradually, to: .hold) == .leftSellZone)
        #expect(NotificationPolicy.buyCall(score: 68, threshold: 60, announced: .buy) == .buy)
        #expect(NotificationPolicy.buyCall(score: 66, threshold: 60, announced: .buy) == .buyGradually)
        #expect(NotificationPolicy.sellCall(score: 58, threshold: 60, announced: .sellGradually) == .sellGradually)
    }
}
