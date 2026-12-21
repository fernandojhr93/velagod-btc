import Foundation
import Testing
@testable import DXYBitcoin

@Suite("Veredictos de ¿Compro? y ¿Vendo?")
struct DecisionTests {
    @Test("Cuatro veredictos de compra con el umbral 60",
          arguments: [(75.0, BuyCall.buy), (70, .buy), (69.9, .buyGradually), (60, .buyGradually),
                      (59.99, .waitClose), (50, .waitClose), (49.9, .wait), (0, .wait)])
    func buyCall(score: Double, expected: BuyCall) {
        #expect(BuyCall(score: score, buyThreshold: 60) == expected)
    }

    @Test("Cuatro veredictos de venta con el umbral 60",
          arguments: [(70.0, SellCall.sell), (60, .sellGradually), (50, .watch), (49.9, .hold)])
    func sellCall(score: Double, expected: SellCall) {
        #expect(SellCall(score: score, sellThreshold: 60) == expected)
    }

    @Test("La puntuación en pantalla se redondea hacia abajo y el texto de lo que falta concuerda")
    func scoreText() {
        #expect(ScoreText.display(59.6) == 59)
        #expect(ScoreText.missing(score: 59.6, threshold: 60) == 1)
        #expect(ScoreText.missingSentence(score: 59.6, threshold: 60, zone: "compra") == "Falta 1 punto para la zona de compra (60).")
        #expect(ScoreText.missingSentence(score: 56.26, threshold: 60, zone: "compra") == "Faltan 4 puntos para la zona de compra (60).")
    }

    @Test("Decisión actual con los datos fijos")
    func currentDecision() throws {
        let r = try Fixtures.result()
        let d = try #require(Decision(result: r))
        #expect(d.call == .waitClose)
        #expect(d.displayScore == 56)
        #expect(d.dollarState == .squeezing)
        #expect(d.isProvisional)
        #expect(!d.buyingAgainstDollar)
        #expect(d.pillars.map(\.title) == ["El dólar (DXY)", "Precio de BTC", "Valoración"])
        #expect(d.pillars[0].status == .bad)
        #expect(d.pillars[1].status == .good)     // 63 % bajo máximos
        #expect(d.pillars[2].status == .good)     // 0,66x su media de 200 semanas
        #expect(d.nextStep.hasPrefix("Faltan 4 puntos para la zona de compra (60)."))
        #expect(d.triggers.count == 5)
    }

    @Test("Aviso en pantalla cuando hay zona de compra con el dólar apretando (junio de 2022)")
    func buyingAgainstDollar() throws {
        let p = try Fixtures.payload()
        let cut = DayParser.date("2022-06-20")!
        let partial = MarketCache.Payload(dxy: p.dxy.filter { $0.date < cut }, btc: p.btc.filter { $0.date < cut },
                                          fetchedAt: cut)
        let r = MarketUpdater.analyze(partial, params: EngineParams(), now: cut)
        let d = try #require(Decision(result: r))
        #expect(d.date == day("2022-06-13"))
        #expect(d.call.isBuy)
        #expect(d.buyingAgainstDollar)
        #expect(d.plan.contains("el dólar todavía aprieta"))
    }

    @Test("Decisión de venta: tramos ordenados y sin rayas en los textos")
    func sellDecision() throws {
        let r = try Fixtures.result()
        let d = try #require(SellDecision(result: r))
        #expect(d.call == .hold)
        #expect(d.tranches.count == 3)
        let prices = d.tranches.compactMap(\.target.price)
        #expect(prices == prices.sorted())
        for text in [d.nextStep] + d.triggers.map(\.detail) + d.pillars.map(\.detail) {
            #expect(!text.contains("—"))
            #expect(!text.contains("–"))
        }
    }
}
