import SwiftUI

/// Pestaña "¿Compro?": la respuesta al grano.
struct DecisionView: View {
    @Environment(MarketStore.self) private var store
    @State private var showGuide = false

    var body: some View {
        List {
            StatusSection()
            if let result = store.result, let decision = Decision(result: result) {
                Section {
                    VerdictHeader(question: "¿Es momento de comprar BTC?",
                                  headline: decision.call.headline,
                                  oneLiner: decision.call.oneLiner,
                                  icon: decision.call.icon,
                                  color: decision.call.color)
                    ScoreBar(title: "Puntuación de compra", score: decision.score, threshold: decision.threshold,
                             tint: decision.call.color, lowLabel: "Esperar",
                             highLabel: "Comprar desde \(Int(decision.threshold))")
                    if decision.buyingAgainstDollar {
                        Label("El dólar todavía aprieta. En 2022 BTC siguió cayendo meses tras una señal así: mejor compras pequeñas y escalonadas.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } footer: {
                    WeekCaption(date: decision.date, provisional: decision.isProvisional)
                }

                Section("Por qué") {
                    ForEach(decision.pillars) { PillarRow(pillar: $0) }
                }

                Section("Qué hacer ahora") {
                    Text(decision.nextStep)
                }

                if let last = result.signals.last {
                    Section("La última vez que dijo comprar") {
                        LabeledContent("Fecha", value: Fmt.date(last.date) + (last.provisional ? " (provisional)" : ""))
                        LabeledContent("Precio de BTC", value: Fmt.usd(last.btcPrice))
                        LabeledContent("Un año después") {
                            Text(last.return52w.map { Fmt.pct($0) } ?? "aún no ha pasado un año")
                                .foregroundStyle(last.return52w.map { $0 >= 0 ? Color.green : Color.red } ?? .secondary)
                        }
                    }
                    .monospacedDigit()
                }

                Section {
                    Button { showGuide = true } label: {
                        Label("¿Cuándo es momento de comprar?", systemImage: "questionmark.circle")
                    }
                } footer: {
                    DisclaimerText()
                }
            }
        }
        .navigationTitle("¿Compro?")
        .refreshable { await store.load() }
        .commonToolbar()
        .sheet(isPresented: $showGuide) { BuyingGuideView() }
    }
}

/// Explicación sencilla de cuándo comprar y cuándo esperar.
struct BuyingGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("La idea en una frase") {
                    Text("Los grandes suelos de Bitcoin han llegado cuando el dólar termina una subida fuerte y empieza a bajar, con BTC ya muy castigado.")
                }
                Section("Es momento de comprar cuando…") {
                    step(1, "El dólar (DXY) ha subido fuerte en los últimos meses y ya ha girado a la baja: cierra semanas por debajo de su media de 13 semanas y esa media baja.")
                    step(2, "BTC ha caído mucho desde su máximo (cuanto más cerca del 70 %, mejor).")
                    step(3, "BTC cotiza cerca de su media de 200 semanas, su precio de largo plazo.")
                }
                Section("Conviene esperar cuando…") {
                    bullet("El dólar sigue subiendo con fuerza: en 2014-15, 2018 y 2022 BTC siguió cayendo mientras duró.")
                    bullet("BTC está cerca de máximos, aunque el dólar baje: el riesgo de comprar caro es alto.")
                    bullet("BTC parece barato, pero el dólar aún no ha girado: suele quedar un último tramo de caída.")
                }
                Section("Los cuatro veredictos") {
                    ForEach(BuyCall.allCases, id: \.self) { c in
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.headline).font(.headline)
                                Text(c.oneLiner).font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: c.icon).foregroundStyle(c.color)
                        }
                    }
                }
                Section("Cómo comprar") {
                    Text("Nunca todo de golpe: reparte en varias compras semanales. El modelo usa velas semanales, así que la señal de la semana en curso puede cambiar hasta el cierre del domingo.")
                }
            }
            .navigationTitle("Cuándo comprar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Entendido", systemImage: "checkmark", role: .confirm) { dismiss() }
                }
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "\(n).circle.fill").foregroundStyle(.tint)
        }
    }

    private func bullet(_ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
        }
    }
}
