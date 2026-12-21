import SwiftUI

enum HistorySide: String, CaseIterable, Identifiable {
    case buy = "Compras", sell = "Ventas"
    var id: String { rawValue }
}

struct HistoryView: View {
    @Environment(MarketStore.self) private var store
    @State private var side: HistorySide = .buy

    var body: some View {
        List {
            Section {
                Picker("Tipo de señal", selection: $side) {
                    ForEach(HistorySide.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if let result = store.result {
                switch side {
                case .buy: buyHistory(result)
                case .sell: sellHistory(result)
                }
            }
        }
        .navigationTitle("Histórico")
        .sensoryFeedback(.selection, trigger: side)
        .commonToolbar()
    }

    @ViewBuilder
    private func buyHistory(_ result: AnalysisResult) -> some View {
        let signals = result.signals
        let r52 = signals.compactMap(\.return52w)
        Section {
            LabeledContent("Señales históricas", value: "\(signals.count)")
            if !r52.isEmpty {
                LabeledContent("En positivo a 52 semanas", value: "\(r52.filter { $0 > 0 }.count) de \(r52.count)")
                LabeledContent("Rentabilidad media a 52 semanas", value: Fmt.pct(r52.reduce(0, +) / Double(r52.count)))
                LabeledContent("Mediana a 52 semanas", value: Fmt.pct(median(r52)))
            }
        } header: {
            Text("Resumen del backtest")
        } footer: {
            Text("Señal: primera semana en que la puntuación llega a \(Int(result.params.buyThreshold)) viniendo de abajo, con al menos 26 semanas entre señales. Es un ajuste sobre datos pasados (pocos ciclos): úsalo como contexto, no como garantía.")
        }
        .monospacedDigit()

        Section("Señales, más recientes primero") {
            if signals.isEmpty {
                Text("Ninguna con los ajustes actuales.").foregroundStyle(.secondary)
            }
            ForEach(signals.reversed()) { s in
                SignalRow(date: s.date, price: s.btcPrice, dxy: s.dxy, score: s.score, provisional: s.provisional,
                          isSell: false, metrics: [
                            Metric(title: "26 semanas", value: s.return26w, goodWhenPositive: true),
                            Metric(title: "52 semanas", value: s.return52w, goodWhenPositive: true),
                            Metric(title: s.forward.windowComplete ? "Peor caída" : "Peor caída hasta hoy",
                                   value: s.worstDrawdown, goodWhenPositive: true),
                          ])
            }
        }
    }

    @ViewBuilder
    private func sellHistory(_ result: AnalysisResult) -> some View {
        let signals = result.sellSignals
        let r52 = signals.compactMap(\.return52w)
        let avoided = signals.compactMap(\.avoidedDrop)
        Section {
            LabeledContent("Señales de venta", value: "\(signals.count)")
            if !r52.isEmpty {
                LabeledContent("BTC más barato a 52 semanas", value: "\(r52.filter { $0 < 0 }.count) de \(r52.count)")
                LabeledContent("Mediana a 52 semanas", value: Fmt.pct(median(r52)))
            }
            if !avoided.isEmpty {
                LabeledContent("Caída media evitada", value: Fmt.pct(avoided.reduce(0, +) / Double(avoided.count)))
            }
        } header: {
            Text("Resumen del backtest de venta")
        } footer: {
            Text("Señal: primera semana en que la puntuación de venta llega a \(Int(result.params.sellThreshold)) viniendo de abajo, con al menos 26 semanas entre señales. Una buena señal de venta va seguida de precios más bajos. La liquidez de la Fed solo puntúa cuando hay datos; en el resto se usa el dólar. Pocos ciclos: contexto, no garantía.")
        }
        .monospacedDigit()

        Section("Señales de venta, más recientes primero") {
            if signals.isEmpty {
                Text("Ninguna con los ajustes actuales.").foregroundStyle(.secondary)
            }
            ForEach(signals.reversed()) { s in
                SignalRow(date: s.date, price: s.btcPrice, dxy: s.dxy, score: s.score, provisional: s.provisional,
                          isSell: true, metrics: [
                            Metric(title: "26 semanas", value: s.return26w, goodWhenPositive: false),
                            Metric(title: "52 semanas", value: s.return52w, goodWhenPositive: false),
                            Metric(title: "Caída evitada", value: s.avoidedDrop, goodWhenPositive: false),
                            Metric(title: "Subida perdida", value: s.missedGain, goodWhenPositive: false),
                          ])
            }
        }
    }

    private func median(_ v: [Double]) -> Double? {
        guard !v.isEmpty else { return nil }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

private struct Metric: Identifiable {
    var id: String { title }
    let title: String
    let value: Double?
    /// En una compra, subir es bueno (verde); en una venta, que el precio baje después es un acierto.
    let goodWhenPositive: Bool

    var color: Color {
        guard let v = value, v != 0 else { return .secondary }
        return (v > 0) == goodWhenPositive ? .green : .red
    }
}

private struct SignalRow: View {
    let date: Date
    let price: Double
    let dxy: Double
    let score: Double
    let provisional: Bool
    let isSell: Bool
    let metrics: [Metric]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: isSell ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill")
                    .foregroundStyle(isSell ? Palette.sell : Palette.buy)
                    .accessibilityHidden(true)
                Text(Fmt.date(date)).font(.headline)
                Spacer()
                Text("Puntuación \(ScoreText.display(score))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if provisional {
                Label("Provisional: la semana aún no ha cerrado", systemImage: "clock.badge")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            HStack {
                Text("BTC \(Fmt.usd(price))")
                Spacer()
                Text("DXY \(Fmt.num(dxy))").foregroundStyle(.secondary)
            }
            .font(.subheadline)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) { metricViews }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow { ForEach(metrics.prefix(2)) { metricView($0) } }
                    GridRow { ForEach(metrics.dropFirst(2)) { metricView($0) } }
                }
            }
        }
        .monospacedDigit()
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isSell ? "Señal de venta del \(Fmt.date(date))" : "Señal de compra del \(Fmt.date(date))")
    }

    @ViewBuilder private var metricViews: some View {
        ForEach(metrics) { metricView($0) }
    }

    private func metricView(_ m: Metric) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(m.title).font(.caption).foregroundStyle(.secondary)
            Text(m.value == nil ? "pendiente" : Fmt.pct(m.value))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(m.color)
        }
    }
}
