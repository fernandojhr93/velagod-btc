import SwiftUI

// Lenguaje visual de Apple: colores semánticos del sistema (se adaptan solos a modo claro, oscuro
// y alto contraste), tipografía del sistema con Dynamic Type y listas agrupadas nativas.
// El cristal (Liquid Glass) lo ponen las barras, pestañas, menús y hojas del sistema; aquí no
// se pinta ningún fondo propio que lo tape.

extension BuyCall {
    var color: Color {
        switch self {
        case .buy: return .green
        case .buyGradually: return .teal
        case .waitClose: return .orange
        case .wait: return .red
        }
    }
}

extension SellCall {
    var color: Color {
        switch self {
        case .sell: return .red
        case .sellGradually: return .orange
        case .watch: return .yellow
        case .hold: return .green
        }
    }
}

extension PillarStatus {
    var color: Color {
        switch self {
        case .good: return .green
        case .partial: return .orange
        case .bad: return .red
        }
    }

    /// En "¿Vendo?" un pilar "bueno" es el que empuja a vender: se pinta como alerta.
    var sellIcon: String {
        switch self {
        case .good: return "flame.fill"
        case .partial: return "circle.lefthalf.filled"
        case .bad: return "minus.circle.fill"
        }
    }

    var sellColor: Color {
        switch self {
        case .good: return .red
        case .partial: return .orange
        case .bad: return .green
        }
    }
}

extension Regime {
    var color: Color {
        switch self {
        case .normal: return .clear
        case .dollarUpBTCDown: return .red.opacity(0.16)
        case .dollarUpBTCUp: return .gray.opacity(0.22)
        }
    }
}

enum Palette {
    static let dxy = Color.blue
    static let btc = Color.orange
    static let liquidity = Color.teal
    static let buy = Color.green
    static let sell = Color.red
    static let valuation = Color.purple
}

// MARK: - Piezas comunes

/// Cabecera del veredicto: icono del sistema sobre su color, pregunta y respuesta.
struct VerdictHeader: View {
    let question: String
    let headline: String
    let oneLiner: String
    let icon: String
    let color: Color
    @ScaledMetric(relativeTo: .title) private var tile = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: tile, height: tile)
                    .background(color.gradient, in: .rect(cornerRadius: tile * 0.27, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(question)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(headline)
                        .font(.title.bold())
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(oneLiner)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Barra de 0 a 100 con la marca del umbral.
struct ScoreBar: View {
    let title: String
    let score: Double
    let threshold: Double
    let tint: Color
    let lowLabel: String
    let highLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text("\(ScoreText.display(score)) / 100")
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(tint.gradient).frame(width: max(6, w * min(1, max(0, score) / 100)))
                    Capsule()
                        .fill(Color.primary)
                        .frame(width: 2, height: 16)
                        .offset(x: w * threshold / 100 - 1)
                }
            }
            .frame(height: 8)
            HStack {
                Text(lowLabel)
                Spacer()
                Text(highLabel)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(ScoreText.display(score)) de 100. \(highLabel).")
    }
}

/// Componente de la puntuación con un indicador lineal del sistema.
struct ComponentGauge: View {
    let title: String
    let value: Double
    let max: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer()
                Text("\(Int(value.rounded())) de \(Int(max))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .font(.subheadline)
            Gauge(value: Swift.min(value, max), in: 0...max) { Text(title) }
                .gaugeStyle(.linearCapacity)
                .labelsHidden()
                .tint(color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(value.rounded())) de \(Int(max)) puntos")
    }
}

/// Fila de un pilar de la decisión.
struct PillarRow: View {
    let pillar: Pillar
    var icon: String? = nil
    var color: Color? = nil

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(pillar.title).font(.headline)
                Text(pillar.detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon ?? pillar.status.icon)
                .foregroundStyle(color ?? pillar.status.color)
                .font(.title3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(pillar.status.accessibilityText)
    }
}

/// Fila de un gatillo o señal de techo.
struct TriggerRow: View {
    let trigger: Trigger
    var okIcon = "checkmark.circle.fill"
    var okColor: Color = .green

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(trigger.title).font(.subheadline.weight(.semibold))
                Text(trigger.detail).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: trigger.ok ? okIcon : "circle")
                .foregroundStyle(trigger.ok ? okColor : Color.secondary)
                .font(.title3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(trigger.ok ? "Se cumple" : "No se cumple")
    }
}

/// Avisos de conexión, de error y de fuente alternativa, como sección de la lista.
struct StatusSection: View {
    @Environment(MarketStore.self) private var store

    private var messages: [(id: String, text: String, icon: String)] {
        var out: [(String, String, String)] = []
        if !store.isOnline {
            out.append(("offline", "Sin conexión. Se actualizará sola al volver la conexión.", "wifi.slash"))
        } else if let msg = store.errorMessage, store.result != nil {
            out.append(("error", msg, "exclamationmark.triangle.fill"))
        }
        if store.usesAlternativeSource {
            out.append(("alt", "Yahoo Finance no respondió: las últimas semanas vienen del BCE (DXY calculado) y de Coinbase. Pueden diferir unas décimas.", "arrow.triangle.branch"))
        }
        return out
    }

    var body: some View {
        let items = messages
        if !items.isEmpty {
            Section {
                ForEach(items, id: \.id) { item in
                    Label {
                        Text(item.text).font(.footnote)
                    } icon: {
                        Image(systemName: item.icon).foregroundStyle(.orange)
                    }
                }
            }
        }
    }
}

/// Texto legal al pie de las pantallas.
struct DisclaimerText: View {
    var text = "Herramienta de análisis personal basada en relaciones históricas (pocos ciclos) que pueden dejar de cumplirse. No es asesoramiento financiero."

    var body: some View {
        Text(text)
    }
}

/// "Semana del 21 dic 2026", con la advertencia de vela en curso.
struct WeekCaption: View {
    let date: Date
    let provisional: Bool

    var body: some View {
        Label {
            Text(provisional
                 ? "Semana del \(Fmt.date(date)), aún abierta: puede cambiar hasta el cierre del domingo."
                 : "Semana del \(Fmt.date(date)).")
        } icon: {
            Image(systemName: provisional ? "clock.badge" : "calendar")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
