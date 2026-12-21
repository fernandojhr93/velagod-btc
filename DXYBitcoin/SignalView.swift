import SwiftUI

/// Pestaña "Señal": la puntuación de compra en detalle, con el mismo veredicto que "¿Compro?".
struct SignalView: View {
    @Environment(MarketStore.self) private var store

    var body: some View {
        List {
            StatusSection()
            if let result = store.result, let decision = Decision(result: result),
               let row = result.latest, let comps = row.components {
                Section {
                    ScoreHeader(decision: decision)
                } footer: {
                    WeekCaption(date: decision.date, provisional: decision.isProvisional)
                }

                Section("Qué hacer") {
                    Text(decision.plan)
                }

                Section {
                    ForEach(decision.triggers) { TriggerRow(trigger: $0) }
                } header: {
                    Text("Gatillos del patrón")
                } footer: {
                    Text("El patrón del gráfico: compra cuando el dólar termina una subida fuerte y gira, con BTC ya castigado.")
                }

                Section("Desglose de la puntuación") {
                    ComponentGauge(title: "Giro del dólar", value: comps.dollarTurn, max: ScoreComponents.maxDollarTurn, color: Palette.dxy)
                    ComponentGauge(title: "Caída de BTC desde máximos", value: comps.drawdown, max: ScoreComponents.maxDrawdown, color: Palette.btc)
                    ComponentGauge(title: "Valoración (media de 200 semanas)", value: comps.valuation, max: ScoreComponents.maxValuation, color: Palette.valuation)
                    ComponentGauge(title: "Castigo en 26 semanas", value: comps.momentum, max: ScoreComponents.maxMomentum, color: Palette.liquidity)
                }

                Section {
                    LabeledContent("Bitcoin", value: Fmt.usd(row.btc))
                    LabeledContent("DXY", value: Fmt.num(row.dxy))
                    LabeledContent("DXY en 26 semanas", value: Fmt.pct(row.dxyChange26w))
                    LabeledContent("BTC en 26 semanas", value: Fmt.pct(row.btcChange26w))
                    LabeledContent("BTC bajo su máximo", value: Fmt.pct(-row.btcDrawdown))
                    if let c = result.correlation52w {
                        LabeledContent("Correlación DXY y BTC (52 semanas)", value: Fmt.num(c))
                    }
                    if let d = store.lastUpdated {
                        LabeledContent("Actualizado", value: Fmt.relative(d))
                    }
                } header: {
                    Text("Mercado")
                } footer: {
                    DisclaimerText(text: "Herramienta de análisis personal basada en una correlación histórica que puede dejar de cumplirse. No es asesoramiento financiero. Datos semanales de Yahoo Finance (DX-Y.NYB y BTC-USD); la última semana está en curso.")
                }
                .monospacedDigit()
            }
        }
        .navigationTitle("Señal")
        .refreshable { await store.load() }
        .commonToolbar()
    }
}

/// Anillo con la puntuación y el veredicto.
private struct ScoreHeader: View {
    let decision: Decision
    @ScaledMetric(relativeTo: .largeTitle) private var size = 104

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 11)
                Circle()
                    .trim(from: 0, to: min(1, decision.score / 100))
                    .stroke(decision.call.color.gradient, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(decision.displayScore)")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("de 100").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: size, height: size)

            VStack(alignment: .leading, spacing: 6) {
                Text(decision.call.headline).font(.title2.bold())
                Label(decision.dollarState.title, systemImage: "dollarsign.arrow.circlepath")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Compra desde \(Int(decision.threshold))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Puntuación de compra")
        .accessibilityValue("\(decision.displayScore) de 100. \(decision.call.headline). \(decision.dollarState.title).")
    }
}
