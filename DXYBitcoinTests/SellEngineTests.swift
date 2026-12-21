import Foundation
import Testing
@testable import DXYBitcoin

@Suite("Motor de venta")
struct SellEngineTests {
    @Test("Señales de venta históricas sin datos de la Fed (el dólar puntúa sobre 35)")
    func historicalSellSignals() throws {
        let r = try Fixtures.result()
        let expected: [(String, Double, Double, Double)] = [
            ("2016-12-19", 67.26, 896.18, -0.0830),
            ("2017-07-17", 62.98, 2730.40, 0),
            ("2018-05-07", 61.15, 8723.94, -0.6271),
            ("2019-05-20", 63.86, 8673.22, -0.3783),
            ("2020-12-14", 65.00, 23477.29, 0),
            ("2021-10-04", 66.48, 54771.58, -0.6567),
            ("2024-03-04", 62.50, 69019.79, -0.2054),
            ("2024-11-18", 65.27, 98013.82, -0.2020),
        ]
        #expect(r.sellSignals.count == expected.count)
        for (s, e) in zip(r.sellSignals, expected) {
            #expect(s.date == day(e.0))
            #expect(abs(s.score - e.1) < 0.01)
            #expect(abs(s.btcPrice - e.2) < 0.01)
            #expect(abs(try #require(s.avoidedDrop) - e.3) < 0.0001)
            #expect(try #require(s.missedGain) >= 0)
        }
        let last = try #require(r.latest?.sellScore)
        #expect(abs(last - 35) < 1e-9)   // dólar apretando (35) sin valoración, máximos ni euforia
    }

    @Test("Liquidez: dólar 20 + Fed 15; sin Fed el dólar se escala a 35")
    func liquidityPoints() {
        #expect(SellEngine.liquidityPoints(state: .squeezing, liquidityChange: nil) == 35)
        #expect(SellEngine.liquidityPoints(state: .firm, liquidityChange: nil) == 14.0 * 35 / 20)
        #expect(SellEngine.liquidityPoints(state: .turning, liquidityChange: nil) == 0)
        #expect(SellEngine.liquidityPoints(state: .squeezing, liquidityChange: -0.05) == 35)
        #expect(SellEngine.liquidityPoints(state: .squeezing, liquidityChange: 0.02) == 20)
        #expect(abs(SellEngine.netLiquidityPoints(change13w: -0.015) - 7.5) < 1e-9)
    }

    @Test("El precio de venta recomendado alcanza justo la puntuación buscada")
    func targetPrice() {
        let ctx = SellContext(liquidityPoints: 20, athBefore: 100_000, btc26wAgo: 60_000,
                              longSMASumExcl: 50_000 * 199, longSMAWindow: 200)
        let current = 80_000.0
        guard case .price(let p) = SellEngine.price(forScore: 60, ctx: ctx, current: current) else {
            Issue.record("Debería haber un precio")
            return
        }
        #expect(p > current)
        #expect(abs(SellEngine.components(price: p, ctx: ctx).total - 60) < 0.01)
        #expect(SellEngine.components(price: p * 0.99, ctx: ctx).total < 60)
        #expect(SellEngine.price(forScore: 10, ctx: ctx, current: current) == .reached)
        let dry = SellContext(liquidityPoints: 0, athBefore: 100_000, btc26wAgo: 1_000_000,
                              longSMASumExcl: 1_000_000 * 199, longSMAWindow: 200)
        #expect(SellEngine.price(forScore: 99, ctx: dry, current: 10_000) == .unreachable)
    }

    @Test("Liquidez neta de la Fed: balance menos TGA menos repos, en miles de millones")
    func netLiquidity() {
        let walcl = [PricePoint].weekly([7_000_000, 7_100_000, 7_200_000])     // millones
        let tga = [PricePoint].weekly([800, 700, 600])                            // miles de millones
        let rrp = [PricePoint].weekly([500, 400])                                 // falta la última semana
        let net = FredLiquidityService.netLiquidity(walcl: walcl, tga: tga, rrp: rrp)
        #expect(net.map(\.close) == [5_700, 6_000, 6_200])
    }

    @Test("CSV de FRED: cabecera, huecos con punto y líneas vacías")
    func fredCSV() {
        let csv = "observation_date,WALCL\n2024-01-03,7713598\n2024-01-10,.\n\n2024-01-17,7680000\n"
        let points = FredLiquidityService.parseCSV(csv)
        #expect(points.count == 2)
        #expect(points.first?.date == day("2024-01-03"))
        #expect(points.last?.close == 7_680_000)
    }
}
