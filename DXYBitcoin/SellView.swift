import SwiftUI

/// Pestaña "¿Vendo?": si conviene recoger beneficios y a qué precio.
struct SellView: View {
    @Environment(MarketStore.self) private var store

    var body: some View {
        List {
            StatusSection()
            if let result = store.result, let decision = SellDecision(result: result) {
                Section {
                    VerdictHeader(question: "¿Es momento de vender BTC?",
                                  headline: decision.call.headline,
                                  oneLiner: decision.call.oneLiner,
                                  icon: decision.call.icon,
                                  color: decision.call.color)
                    if let target = decision.recommendedPrice {
                        LabeledContent {
                            Text(Fmt.usd(target)).font(.title3.bold()).monospacedDigit().foregroundStyle(.primary)
                        } label: {
                            Text("Precio de venta recomendado")
                            Text("BTC ahora \(Fmt.usd(decision.price)), falta un \(Fmt.pct(target / decision.price - 1, signed: false))")
                        }
                    }
                    ScoreBar(title: "Puntuación de venta", score: decision.score, threshold: decision.threshold,
                             tint: decision.call.color, lowLabel: "Mantener",
                             highLabel: "Vender desde \(Int(decision.threshold))")
                } footer: {
                    WeekCaption(date: decision.date, provisional: decision.isProvisional)
                }

                Section {
                    ForEach(decision.tranches) { TrancheRow(tranche: $0, current: decision.price) }
                    if let stop = decision.trendStop {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Protección: \(Fmt.usd(stop))").font(.headline).monospacedDigit()
                                Text("Media de 20 semanas. Si BTC cierra una semana por debajo estando en zona de venta, vende el siguiente tramo sin esperar al precio.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "shield.lefthalf.filled").foregroundStyle(.blue)
                        }
                    }
                } header: {
                    Text("Precios de venta recomendados")
                } footer: {
                    Text("Calculados con el dólar y la liquidez de esta semana: se recalculan solos cada semana. El 25 % restante se mantiene como posición de largo plazo.")
                }

                Section("Por qué") {
                    ForEach(decision.pillars) { p in
                        PillarRow(pillar: p, icon: p.status.sellIcon, color: p.status.sellColor)
                    }
                }

                Section("Qué hacer ahora") {
                    Text(decision.nextStep)
                }

                Section("Señales de techo") {
                    ForEach(decision.triggers) {
                        TriggerRow(trigger: $0, okIcon: "exclamationmark.circle.fill", okColor: .red)
                    }
                }

                if let row = result.latest, let sell = row.sell {
                    Section("Desglose de la puntuación de venta") {
                        ComponentGauge(title: decision.usesLiquidity ? "Liquidez (dólar y Fed)" : "Liquidez (solo dólar)",
                                       value: sell.liquidity, max: SellComponents.maxLiquidity, color: Palette.liquidity)
                        ComponentGauge(title: "Valoración (media de 200 semanas)", value: sell.valuation,
                                       max: SellComponents.maxValuation, color: Palette.valuation)
                        ComponentGauge(title: "Cerca de máximos", value: sell.nearATH,
                                       max: SellComponents.maxNearATH, color: Palette.btc)
                        ComponentGauge(title: "Euforia en 26 semanas", value: sell.euphoria,
                                       max: SellComponents.maxEuphoria, color: Palette.sell)
                    }
                }

                if let last = result.sellSignals.last {
                    Section {
                        LabeledContent("Fecha", value: Fmt.date(last.date) + (last.provisional ? " (provisional)" : ""))
                        LabeledContent("Precio de BTC", value: Fmt.usd(last.btcPrice))
                        LabeledContent("Un año después") {
                            Text(last.return52w.map { Fmt.pct($0) } ?? "aún no ha pasado un año")
                                .foregroundStyle(last.return52w.map { $0 <= 0 ? Color.green : Color.red } ?? .secondary)
                        }
                    } header: {
                        Text("La última vez que dijo vender")
                    } footer: {
                        DisclaimerText(text: "Vender por tramos reduce el riesgo de equivocarse de techo. Herramienta de análisis personal basada en relaciones históricas (pocos ciclos) que pueden dejar de cumplirse. No es asesoramiento financiero.")
                    }
                    .monospacedDigit()
                }
            }
        }
        .navigationTitle("¿Vendo?")
        .refreshable { await store.load() }
        .commonToolbar()
    }
}

private struct TrancheRow: View {
    let tranche: SellTranche
    let current: Double

    var body: some View {
        LabeledContent {
            Text(priceText)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(tranche.target == .reached ? Color.red : .primary)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vender un \(Fmt.pct(tranche.share, signed: false))").font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "\(tranche.index).circle.fill").foregroundStyle(color)
            }
        }
    }

    private var color: Color {
        switch tranche.target {
        case .reached: return .red
        case .price: return .orange
        case .unreachable: return .secondary
        }
    }

    private var priceText: String {
        switch tranche.target {
        case .reached: return "Ya"
        case .price(let p): return Fmt.usd(p)
        case .unreachable: return "Sin precio"
        }
    }

    private var detail: String {
        let score = "puntuación de venta \(Int(tranche.score))"
        switch tranche.target {
        case .reached:
            return "Activo: se alcanza la \(score) al precio actual."
        case .price(let p):
            return "Se activa con \(score), a \(Fmt.pct(p / current - 1)) del precio actual."
        case .unreachable:
            return "Con la liquidez actual no se alcanza la \(score) a ningún precio razonable. Llegaría con un dólar al alza o la Fed drenando liquidez."
        }
    }
}
