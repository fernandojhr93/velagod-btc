import Foundation
import Testing
@testable import DXYBitcoin

/// Motor de compra con los datos reales fijos. Los valores esperados se han calculado con una
/// réplica independiente del modelo del README (en Python) sobre los mismos datos.
@Suite("Motor de señales de compra")
struct SignalEngineTests {
    @Test("Las filas alinean las dos series por semana ISO sin huecos")
    func alignment() throws {
        let r = try Fixtures.result()
        #expect(r.rows.count == 641)
        #expect(r.rows.first?.date == day("2014-09-15"))
        #expect(r.rows.last?.date == day("2026-12-21"))
        for (a, b) in zip(r.rows, r.rows.dropFirst()) {
            #expect(b.date.timeIntervalSince(a.date) == 7 * 86_400)
        }
    }

    @Test("Pesos: el total es la suma de los cuatro componentes y nunca pasa de su máximo")
    func weights() throws {
        let r = try Fixtures.result()
        let scored = r.rows.compactMap(\.components)
        #expect(scored.count == 641 - 52)
        for c in scored {
            #expect(c.dollarTurn >= 0 && c.dollarTurn <= ScoreComponents.maxDollarTurn)
            #expect(c.drawdown >= 0 && c.drawdown <= ScoreComponents.maxDrawdown)
            #expect(c.valuation >= 0 && c.valuation <= ScoreComponents.maxValuation)
            #expect(c.momentum >= 0 && c.momentum <= ScoreComponents.maxMomentum)
            #expect(abs(c.total - (c.dollarTurn + c.drawdown + c.valuation + c.momentum)) < 1e-9)
            if c.dollarState == .squeezing { #expect(c.dollarTurn == 0) }
        }
        #expect(ScoreComponents.maxDollarTurn + ScoreComponents.maxDrawdown
                + ScoreComponents.maxValuation + ScoreComponents.maxMomentum == 100)
    }

    @Test("Última semana: puntuación, estado del dólar y vela en curso")
    func latest() throws {
        let r = try Fixtures.result()
        let last = try #require(r.latest)
        #expect(last.date == day("2026-12-21"))
        #expect(abs(try #require(last.score) - 56.2641) < 0.001)
        #expect(last.components?.dollarState == .squeezing)
        #expect(last.isPartial)
        #expect(!r.rows[r.rows.count - 2].isPartial)
        #expect(abs(try #require(r.rows[r.rows.count - 2].score) - 56.7359) < 0.001)
    }

    @Test("Señales históricas con el umbral por defecto (60) y 26 semanas entre señales")
    func historicalSignals() throws {
        let r = try Fixtures.result()
        let expected: [(String, Double, Double, Double?, Double?, Double)] = [
            ("2015-09-14", 63.14, 231.21, 0.7895, 1.6377, 0),
            ("2018-11-19", 63.51, 4009.97, 1.1629, 0.7576, -0.1888),
            ("2019-12-09", 60.89, 7152.30, 0.3124, 1.6764, -0.2461),
            ("2020-06-15", 66.33, 9303.63, 1.5235, 2.8370, -0.0247),
            ("2022-06-13", 64.40, 20553.27, -0.1847, 0.2814, -0.2073),
            ("2023-03-20", 77.55, 27994.33, -0.0621, 1.4017, -0.0772),
            ("2023-12-11", 62.72, 41364.66, 0.6110, 1.5214, 0),
            ("2024-09-02", 64.39, 54841.57, 0.4697, 1.0271, 0),
            ("2026-02-02", 64.28, 70264.73, -0.0771, nil, -0.3576),
        ]
        #expect(r.signals.count == expected.count)
        for (s, e) in zip(r.signals, expected) {
            #expect(s.date == day(e.0))
            #expect(abs(s.score - e.1) < 0.01)
            #expect(abs(s.btcPrice - e.2) < 0.01)
            if let r26 = e.3 { #expect(abs(try #require(s.return26w) - r26) < 0.0001) } else { #expect(s.return26w == nil) }
            if let r52 = e.4 { #expect(abs(try #require(s.return52w) - r52) < 0.0001) } else { #expect(s.return52w == nil) }
            #expect(abs(try #require(s.worstDrawdown) - e.5) < 0.0001)
            #expect(!s.provisional)
        }
        // La última señal aún no tiene 52 semanas por delante.
        #expect(r.signals.last?.forward.windowComplete == false)
        #expect(r.signals.first?.forward.windowComplete == true)
    }

    @Test("La peor caída nunca es positiva (antes salía +0,7 %, +0,4 % y +7,9 %)")
    func worstDrawdownNeverPositive() throws {
        for s in try Fixtures.result().signals {
            #expect(try #require(s.worstDrawdown) <= 0)
        }
    }

    @Test("No mira el futuro: cortar los datos en cualquier semana no cambia las puntuaciones anteriores")
    func noLookAhead() throws {
        let p = try Fixtures.payload()
        let full = MarketUpdater.analyze(p, params: EngineParams(), now: Fixtures.now)
        let aligned = SeriesAligner.align(dxy: p.dxy, btc: p.btc)
        for cut in [60, 150, 300, 420, 600] {
            let partial = SignalEngine.analyze(Array(aligned.prefix(cut)), params: EngineParams(), now: Fixtures.now)
            for (a, b) in zip(partial.rows, full.rows) {
                #expect(a.score == b.score)
                #expect(a.sellScore == b.sellScore)
                #expect(a.regime == b.regime)
            }
            // Las señales ya emitidas tampoco cambian (solo sus rentabilidades futuras).
            let before = full.signals.filter { $0.date < aligned[cut - 1].date }.map(\.date)
            #expect(partial.signals.map(\.date).prefix(before.count).elementsEqual(before))
        }
    }

    @Test("Regla de señal: cruce desde abajo y al menos 26 semanas entre señales")
    func signalRule() {
        let t = 60.0
        // Cruce en 0; otro cruce a las 25 semanas (no cuenta); otro a las 26 (sí cuenta).
        var scores: [Double?] = Array(repeating: 50, count: 60)
        scores[0] = 70
        scores[25] = 70
        scores[26] = 50
        scores[27] = 70
        #expect(SignalEngine.signalIndices(scores: scores, threshold: t) == [0, 27])
        // Justo 26 semanas después también vale.
        var exact: [Double?] = Array(repeating: 50, count: 40)
        exact[1] = 65
        exact[27] = 65
        #expect(SignalEngine.signalIndices(scores: exact, threshold: t) == [1, 27])
        // Seguir por encima del umbral no genera señales nuevas.
        let flat: [Double?] = Array(repeating: 80, count: 100)
        #expect(SignalEngine.signalIndices(scores: flat, threshold: t) == [0])
        // Igual al umbral cuenta como cruce.
        #expect(SignalEngine.signalIndices(scores: [50, 60], threshold: t) == [1])
        // Sin puntuación (historia insuficiente) se reinicia el cruce.
        #expect(SignalEngine.signalIndices(scores: [nil, 61], threshold: t) == [1])
    }

    @Test("Umbrales del modelo con datos sintéticos")
    func componentRules() {
        // DXY plano a 100 y BTC subiendo y luego cayendo un 70 % desde el máximo hace 10 semanas.
        var btc = (0..<120).map { 10_000 + Double($0) * 100 }
        let peak = btc.last!
        btc += Array(repeating: peak * 0.3, count: 10)
        let dxy = Array(repeating: 100.0, count: btc.count)
        let rows = SeriesAligner.align(dxy: .weekly(dxy), btc: .weekly(btc))
        let r = SignalEngine.analyze(rows, params: EngineParams(), now: day("2030-01-01"))
        let last = r.rows.last!.components!
        #expect(abs(last.drawdown - 30) < 1e-6)          // 70 % de caída: completo
        #expect(last.dollarState == .firm)               // plano: no baja ni está por debajo de su media
        #expect(last.dollarTurn == 4)
        #expect(abs(last.momentum - 15) < 1e-6)          // más de un 40 % de caída en 26 semanas: completo
        #expect(r.rows.last!.btcDrawdown > 0.699)
    }

    @Test("Un hueco en los datos no desplaza las rentabilidades a 26 y 52 semanas")
    func forwardStatsByDate() {
        let btc: [Double] = (0..<120).map { 100 + Double($0) }
        let dxy = Array(repeating: 100.0, count: btc.count)
        var rows = SeriesAligner.align(dxy: .weekly(dxy), btc: .weekly(btc))
        rows.remove(at: 10)  // falta una semana entre la señal y +26
        let r = SignalEngine.analyze(rows, params: EngineParams(), now: day("2030-01-01"))
        let i = 5
        let f = SignalEngine.forwardStats(r.rows, from: i)
        // 26 semanas después de la semana 5 es la semana 31 (valor 131), aunque falte la 10.
        #expect(abs(try! #require(f.return26w) - (131.0 / 105.0 - 1)) < 1e-12)
        #expect(abs(try! #require(f.return52w) - (157.0 / 105.0 - 1)) < 1e-12)
    }

    @Test("Ajustes: un umbral de compra más alto da menos señales")
    func thresholdChangesSignals() throws {
        let strict = try Fixtures.result(EngineParams(buyThreshold: 70))
        let loose = try Fixtures.result(EngineParams(buyThreshold: 50))
        #expect(strict.signals.count < 9)
        #expect(loose.signals.count >= 9)
    }

    @Test("Bandas: rojas cuando el dólar sube fuerte y BTC cae")
    func regimeBands() throws {
        let r = try Fixtures.result()
        #expect(!r.segments.isEmpty)
        for seg in r.segments {
            #expect(seg.end > seg.start)
            #expect(seg.regime != .normal)
        }
        let june2022 = try #require(r.rows.first { $0.date == day("2022-06-13") })
        #expect(june2022.regime == .dollarUpBTCDown)
    }
}
