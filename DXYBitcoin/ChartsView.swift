import SwiftUI
import Charts

enum ChartRange: String, CaseIterable, Identifiable {
    case all = "Todo", y10 = "10 años", y5 = "5 años", y2 = "2 años"
    var id: String { rawValue }
    var years: Int? {
        switch self {
        case .all: return nil
        case .y10: return 10
        case .y5: return 5
        case .y2: return 2
        }
    }
}

struct ChartsView: View {
    @Environment(MarketStore.self) private var store
    @State private var range: ChartRange = .all
    /// Semana seleccionada al tocar un gráfico (se queda fija hasta volver a tocarla).
    @State private var selectedDate: Date?
    @ScaledMetric(relativeTo: .body) private var tallHeight = 230
    @ScaledMetric(relativeTo: .body) private var shortHeight = 170

    var body: some View {
        List {
            StatusSection()
            if let result = store.result, !result.rows.isEmpty {
                let rows = visibleRows(result.rows)
                let domain = xDomain(rows)
                let segments = visibleSegments(result.segments, in: domain)
                let signals = result.signals.filter { domain.contains($0.date) }
                let sellSignals = result.sellSignals.filter { domain.contains($0.date) }
                let hasLiquidity = rows.contains { $0.netLiquidity != nil }
                let selected = selectedDate.flatMap { d in rows.first { $0.date == d } }

                Section {
                    SelectionSummary(row: selected ?? rows.last!, isSelection: selected != nil) { selectedDate = nil }
                    LegendView(hasLiquidity: hasLiquidity)
                } footer: {
                    Text("Toca un gráfico para ver los valores de esa semana; mantén pulsado y desliza para recorrerlo.")
                }

                Section("Índice dólar (DXY)") {
                    dxyChart(rows: rows, segments: segments, domain: domain, selected: selected)
                }
                Section("Bitcoin (USD, escala logarítmica)") {
                    btcChart(rows: rows, segments: segments, signals: signals, sellSignals: sellSignals,
                             domain: domain, selected: selected)
                }
                if hasLiquidity {
                    Section("Liquidez neta de la Fed (billones de $)") {
                        liquidityChart(rows: rows, segments: segments, domain: domain, selected: selected)
                    }
                }
                Section {
                    scoreChart(rows: rows, segments: segments, domain: domain,
                               threshold: result.params.buyThreshold,
                               sellThreshold: result.params.sellThreshold, selected: selected)
                } header: {
                    Text("Puntuación de compra y de venta")
                } footer: {
                    Text("Velas semanales. Bandas rojas: el DXY sube más de un \(Fmt.pct(result.params.strongDollarThreshold, signed: false)) en 26 semanas y BTC cae. Grises: el dólar sube fuerte y BTC sube. Triángulos verdes: señales de compra; rojos hacia abajo: señales de venta. Liquidez neta: balance de la Fed menos cuenta del Tesoro y repos inversos.")
                }
            }
        }
        .navigationTitle("Gráficos")
        .safeAreaInset(edge: .bottom) {
            if store.result != nil {
                RangeSelector(range: $range)
            }
        }
        .onChange(of: range) { selectedDate = nil }
        .sensoryFeedback(.selection, trigger: selectedDate)
        .sensoryFeedback(.selection, trigger: range)
        .commonToolbar()
    }

    // MARK: - Gráficos

    private func dxyChart(rows: [AnalysisRow], segments: [RegimeSegment], domain: ClosedRange<Date>, selected: AnalysisRow?) -> some View {
        let values = rows.map(\.dxy)
        let lo = (values.min() ?? 70) - 2
        let hi = (values.max() ?? 120) + 2
        return Chart {
            bands(segments)
            ForEach(rows) { r in
                LineMark(x: .value("Semana", r.date), y: .value("DXY", r.dxy), series: .value("Serie", "DXY"))
                    .foregroundStyle(Palette.dxy)
                    .lineStyle(StrokeStyle(lineWidth: 1.6))
            }
            if let s = selected {
                RuleMark(x: .value("Semana", s.date)).foregroundStyle(Color.secondary.opacity(0.6))
                PointMark(x: .value("Semana", s.date), y: .value("DXY", s.dxy))
                    .foregroundStyle(Palette.dxy)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ValueBubble(text: "DXY \(Fmt.num(s.dxy))")
                    }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: lo...hi)
        .selectable(rows: rows, selection: $selectedDate)
        .frame(height: shortHeight)
        .accessibilityLabel("Gráfico del índice dólar")
        .accessibilityValue("Última semana: \(Fmt.num(rows.last?.dxy ?? 0))")
    }

    private func btcChart(rows: [AnalysisRow], segments: [RegimeSegment], signals: [BuySignal], sellSignals: [SellSignal],
                          domain: ClosedRange<Date>, selected: AnalysisRow?) -> some View {
        let values = rows.map(\.btc)
        let lo = (values.min() ?? 100) * 0.8
        let hi = (values.max() ?? 100_000) * 1.25
        let ticks = Self.logTicks(lo: lo, hi: hi)
        return Chart {
            bands(segments)
            ForEach(rows) { r in
                LineMark(x: .value("Semana", r.date), y: .value("BTC", r.btc), series: .value("Serie", "BTC"))
                    .foregroundStyle(Palette.btc)
                    .lineStyle(StrokeStyle(lineWidth: 1.6))
            }
            ForEach(signals) { s in
                PointMark(x: .value("Semana", s.date), y: .value("BTC", s.btcPrice))
                    .symbol(.triangle)
                    .symbolSize(100)
                    .foregroundStyle(Palette.buy)
                    .accessibilityLabel("Señal de compra")
                    .accessibilityValue("\(Fmt.date(s.date)), \(Fmt.usd(s.btcPrice))")
            }
            ForEach(sellSignals) { s in
                PointMark(x: .value("Semana", s.date), y: .value("BTC", s.btcPrice))
                    .symbol {
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.sell)
                    }
                    .accessibilityLabel("Señal de venta")
                    .accessibilityValue("\(Fmt.date(s.date)), \(Fmt.usd(s.btcPrice))")
            }
            if let s = selected {
                RuleMark(x: .value("Semana", s.date)).foregroundStyle(Color.secondary.opacity(0.6))
                PointMark(x: .value("Semana", s.date), y: .value("BTC", s.btc))
                    .foregroundStyle(Palette.btc)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ValueBubble(text: "BTC \(Fmt.usd(s.btc))")
                    }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: lo...hi, type: .log)
        .chartYAxis {
            AxisMarks(values: ticks) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let d = v.as(Double.self) { Text(Fmt.shortBTC(d)) }
                }
            }
        }
        .selectable(rows: rows, selection: $selectedDate)
        .frame(height: tallHeight)
        .accessibilityLabel("Gráfico de Bitcoin en escala logarítmica")
        .accessibilityValue("Última semana: \(Fmt.usd(rows.last?.btc ?? 0)). \(signals.count) señales de compra y \(sellSignals.count) de venta en el periodo.")
    }

    private func liquidityChart(rows: [AnalysisRow], segments: [RegimeSegment], domain: ClosedRange<Date>, selected: AnalysisRow?) -> some View {
        let points = rows.filter { $0.netLiquidity != nil }
        let values = points.compactMap(\.netLiquidity).map { $0 / 1_000 }
        let lo = (values.min() ?? 0) * 0.95
        let hi = (values.max() ?? 10) * 1.05
        return Chart {
            bands(segments)
            ForEach(points) { r in
                LineMark(x: .value("Semana", r.date), y: .value("Liquidez", (r.netLiquidity ?? 0) / 1_000),
                         series: .value("Serie", "Liquidez"))
                    .foregroundStyle(Palette.liquidity)
                    .lineStyle(StrokeStyle(lineWidth: 1.6))
            }
            if let s = selected {
                RuleMark(x: .value("Semana", s.date)).foregroundStyle(Color.secondary.opacity(0.6))
                if let l = s.netLiquidity {
                    PointMark(x: .value("Semana", s.date), y: .value("Liquidez", l / 1_000))
                        .foregroundStyle(Palette.liquidity)
                        .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ValueBubble(text: Fmt.trillions(l))
                        }
                }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: lo...max(hi, lo + 0.1))
        .selectable(rows: rows, selection: $selectedDate)
        .frame(height: shortHeight)
        .accessibilityLabel("Gráfico de la liquidez neta de la Fed")
    }

    private func scoreChart(rows: [AnalysisRow], segments: [RegimeSegment], domain: ClosedRange<Date>,
                            threshold: Double, sellThreshold: Double, selected: AnalysisRow?) -> some View {
        let scored = rows.filter { $0.score != nil }
        return Chart {
            bands(segments)
            ForEach(scored) { r in
                AreaMark(x: .value("Semana", r.date), y: .value("Compra", r.score ?? 0))
                    .foregroundStyle(Palette.buy.opacity(0.18))
                LineMark(x: .value("Semana", r.date), y: .value("Compra", r.score ?? 0), series: .value("Serie", "Compra"))
                    .foregroundStyle(Palette.buy)
                    .lineStyle(StrokeStyle(lineWidth: 1.3))
            }
            ForEach(scored) { r in
                LineMark(x: .value("Semana", r.date), y: .value("Venta", r.sellScore ?? 0), series: .value("Serie", "Venta"))
                    .foregroundStyle(Palette.sell)
                    .lineStyle(StrokeStyle(lineWidth: 1.3))
            }
            RuleMark(y: .value("Umbral de venta", sellThreshold))
                .foregroundStyle(Palette.sell.opacity(0.8))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                .annotation(position: .top, alignment: .trailing) {
                    Text("Venta desde \(Int(sellThreshold))").font(.caption2).foregroundStyle(Palette.sell)
                }
            RuleMark(y: .value("Umbral de compra", threshold))
                .foregroundStyle(Palette.buy.opacity(0.8))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .leading) {
                    Text("Compra desde \(Int(threshold))").font(.caption2).foregroundStyle(Palette.buy)
                }
            if let s = selected {
                RuleMark(x: .value("Semana", s.date)).foregroundStyle(Color.secondary.opacity(0.6))
                if let b = s.score {
                    PointMark(x: .value("Semana", s.date), y: .value("Compra", b))
                        .foregroundStyle(Palette.buy)
                        .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ValueBubble(text: "Compra \(ScoreText.display(b)) · Venta \(ScoreText.display(s.sellScore ?? 0))")
                        }
                }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...100)
        .selectable(rows: rows, selection: $selectedDate)
        .frame(height: shortHeight)
        .accessibilityLabel("Gráfico de las puntuaciones de compra y de venta")
        .accessibilityValue("Última semana: compra \(ScoreText.display(rows.last?.score ?? 0)), venta \(ScoreText.display(rows.last?.sellScore ?? 0)).")
    }

    @ChartContentBuilder
    private func bands(_ segments: [RegimeSegment]) -> some ChartContent {
        ForEach(segments) { seg in
            RectangleMark(xStart: .value("Inicio", seg.start), xEnd: .value("Fin", seg.end))
                .foregroundStyle(seg.regime.color)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Datos visibles

    private func visibleRows(_ rows: [AnalysisRow]) -> [AnalysisRow] {
        guard let years = range.years, let last = rows.last?.date,
              let from = Calendar.current.date(byAdding: .year, value: -years, to: last) else { return rows }
        return rows.filter { $0.date >= from }
    }

    private func xDomain(_ rows: [AnalysisRow]) -> ClosedRange<Date> {
        let first = rows.first?.date ?? Date()
        let last = (rows.last?.date ?? Date()).addingTimeInterval(7 * 86_400)
        return first...max(last, first.addingTimeInterval(86_400))
    }

    private func visibleSegments(_ segs: [RegimeSegment], in domain: ClosedRange<Date>) -> [RegimeSegment] {
        segs.compactMap { s in
            guard s.end > domain.lowerBound, s.start < domain.upperBound else { return nil }
            return RegimeSegment(start: max(s.start, domain.lowerBound),
                                 end: min(s.end, domain.upperBound),
                                 regime: s.regime)
        }
    }

    static func logTicks(lo: Double, hi: Double) -> [Double] {
        var all: [Double] = []
        var decade = 1.0
        while decade <= 10_000_000 {
            for m in [1.0, 2.0, 5.0] {
                let v = m * decade
                if v >= lo && v <= hi { all.append(v) }
            }
            decade *= 10
        }
        if all.count > 7 {
            return all.filter { v in
                let l = log10(v)
                return abs(l - l.rounded()) < 1e-9
            }
        }
        if all.count >= 2 { return all }
        // Rango estrecho: 4 marcas repartidas en escala logarítmica, redondeadas a 2 cifras.
        let ticks = (0..<4).map { k -> Double in
            let v = lo * pow(hi / lo, (Double(k) + 0.5) / 4)
            let mag = pow(10, floor(log10(v)) - 1)
            return (v / mag).rounded() * mag
        }
        return Array(Set(ticks)).sorted()
    }
}

// MARK: - Selección táctil

private extension View {
    /// Tocar selecciona la semana más cercana (o la quita si ya estaba); mantener pulsado y deslizar la recorre.
    /// Un toque rápido no bloquea el desplazamiento de la lista.
    func selectable(rows: [AnalysisRow], selection: Binding<Date?>) -> some View {
        chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    // Gestos de UIKit: a diferencia de LongPressGesture + DragGesture de SwiftUI,
                    // no bloquean el desplazamiento de la lista cuando el dedo empieza sobre el gráfico.
                    .gesture(ChartTapGesture { location in
                        guard let d = nearest(location, proxy: proxy, geo: geo, rows: rows) else { return }
                        selection.wrappedValue = selection.wrappedValue == d ? nil : d
                    })
                    .gesture(ChartScrubGesture { location in
                        guard let d = nearest(location, proxy: proxy, geo: geo, rows: rows) else { return }
                        selection.wrappedValue = d
                    })
            }
        }
    }
}

/// Toque simple sobre el gráfico.
private struct ChartTapGesture: UIGestureRecognizerRepresentable {
    let onTap: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let g = UITapGestureRecognizer()
        g.cancelsTouchesInView = false
        return g
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { onTap(context.converter.localLocation) }
    }
}

/// Mantener pulsado y deslizar para recorrer las semanas. Si el dedo se mueve antes
/// de 0,3 segundos, el gesto falla y la lista se desplaza con normalidad.
private struct ChartScrubGesture: UIGestureRecognizerRepresentable {
    let onChange: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.3
        g.cancelsTouchesInView = false
        return g
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChange(context.converter.localLocation)
        default: break
        }
    }
}

private func nearest(_ location: CGPoint, proxy: ChartProxy, geo: GeometryProxy, rows: [AnalysisRow]) -> Date? {
    guard let plot = proxy.plotFrame else { return nil }
    let x = location.x - geo[plot].origin.x
    guard let date: Date = proxy.value(atX: x) else { return nil }
    return rows.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }?.date
}

// MARK: - Componentes

/// Valor junto al punto seleccionado.
private struct ValueBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.separator))
    }
}

/// Valores de la semana seleccionada o de la última.
private struct SelectionSummary: View {
    let row: AnalysisRow
    let isSelection: Bool
    let clear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(isSelection ? "Semana del \(Fmt.date(row.date))" : "Última semana: \(Fmt.date(row.date))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                if isSelection {
                    Button("Quitar selección", systemImage: "xmark.circle.fill", action: clear)
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.borderless)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    value("BTC", Fmt.usd(row.btc), Palette.btc)
                    value("DXY", Fmt.num(row.dxy), Palette.dxy)
                }
                GridRow {
                    value("Compra", row.score.map { "\(ScoreText.display($0))" } ?? "sin datos", Palette.buy)
                    value("Venta", row.sellScore.map { "\(ScoreText.display($0))" } ?? "sin datos", Palette.sell)
                }
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func value(_ title: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption).foregroundStyle(c)
            Text(v).font(.title3.weight(.semibold))
        }
    }
}

private struct LegendView: View {
    let hasLiquidity: Bool

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 6) {
            swatch(Palette.dxy, "DXY")
            swatch(Palette.btc, "BTC")
            if hasLiquidity { swatch(Palette.liquidity, "Liquidez") }
            swatch(Regime.dollarUpBTCDown.color, "Dólar sube, BTC cae")
            swatch(Regime.dollarUpBTCUp.color, "Dólar sube, BTC sube")
            HStack(spacing: 6) {
                Image(systemName: "triangle.fill").foregroundStyle(Palette.buy).font(.caption2)
                Text("Compra")
                Image(systemName: "arrowtriangle.down.fill").foregroundStyle(Palette.sell).font(.caption2)
                Text("Venta")
            }
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Leyenda")
    }

    private func swatch(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 14, height: 10)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator))
            Text(t)
        }
    }
}

/// Selector de periodo flotante sobre la barra de pestañas: un control, así que va en Liquid Glass.
private struct RangeSelector: View {
    @Binding var range: ChartRange
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(ChartRange.allCases) { r in
                    let isOn = range == r
                    Button {
                        withAnimation(.snappy) { range = r }
                    } label: {
                        Text(r.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isOn ? Color.white : Color.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
                    .glassEffectID(r, in: glass)
                    .accessibilityLabel("Periodo: \(r.rawValue)")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .padding(.bottom, 6)
    }
}
