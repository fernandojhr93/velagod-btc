import SwiftUI

enum Onboarding {
    static let acceptedKey = "onboardingAccepted"
}

/// Bienvenida que aparece la primera vez que se abre la app.
struct OnboardingView: View {
    let onAccept: () -> Void

    @State private var page = 0
    @State private var understood = false
    @State private var notificationsAnswered = false

    private let lastPage = 3

    var body: some View {
        TabView(selection: $page) {
            welcome.tag(0)
            howItWorks.tag(1)
            notifications.tag(2)
            disclaimer.tag(3)
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .interactive))
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { bottomBar }
        .animation(.snappy, value: page)
        .sensoryFeedback(.selection, trigger: page)
        .interactiveDismissDisabled()
    }

    /// Botón principal flotante en Liquid Glass.
    private var bottomBar: some View {
        GlassEffectContainer {
            Group {
                if page < lastPage {
                    Button { page += 1 } label: {
                        Text("Siguiente").frame(maxWidth: .infinity)
                    }
                } else {
                    Button(action: onAccept) {
                        Text("Aceptar y empezar").frame(maxWidth: .infinity)
                    }
                    .disabled(!understood)
                }
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }

    // MARK: - Páginas

    private var welcome: some View {
        OnboardingPage(title: "Te damos la bienvenida a VelaGod",
                       text: "Te dice, al grano, si es buen momento para comprar Bitcoin, para vender o para esperar, según el dólar y la liquidez.") {
            Image("AppLogo")
                .resizable()
                .frame(width: 116, height: 116)
                .clipShape(.rect(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                .accessibilityHidden(true)
        }
    }

    private var howItWorks: some View {
        OnboardingPage(title: "Cómo funciona",
                       text: "Bitcoin sube cuando sobra liquidez y sufre cuando se retira. Los suelos han llegado cuando el dólar (DXY) termina una subida fuerte y gira a la baja; los techos, con BTC caro y eufórico mientras el dólar se endurece y la Fed drena liquidez. La app puntúa de 0 a 100 la compra y la venta y te da precios de venta.") {
            symbol("dollarsign.arrow.circlepath")
        } extra: {
            VStack(alignment: .leading, spacing: 14) {
                feature("checkmark.seal", "¿Compro?", "La respuesta directa: comprar o esperar.")
                feature("chart.line.downtrend.xyaxis", "¿Vendo?", "Cuándo y a qué precio recoger beneficios.")
                feature("scope", "Señal", "La puntuación y los gatillos en detalle.")
                feature("chart.xyaxis.line", "Gráficos", "DXY frente a BTC con las zonas de compra.")
                feature("clock.arrow.circlepath", "Histórico", "Cómo funcionaron las señales pasadas.")
            }
            .padding(.top, 8)
        }
    }

    private var notifications: some View {
        OnboardingPage(title: "Avisos",
                       text: "La app comprueba los datos en segundo plano y te avisa cuando pasa a zona de compra o de venta, cuando el dólar confirma el giro o cuando deja de ser momento de comprar o vender.") {
            symbol("bell.badge")
        } extra: {
            if notificationsAnswered {
                Label("Preferencia guardada. Puedes cambiarla en Ajustes.", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.green)
            } else {
                VStack(spacing: 12) {
                    Button {
                        Task {
                            _ = await SignalNotifier.requestPermission()
                            notificationsAnswered = true
                            page = lastPage
                        }
                    } label: {
                        Label("Activar avisos", systemImage: "bell")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    Button("Ahora no") { notificationsAnswered = true; page = lastPage }
                        .font(.subheadline)
                }
            }
        }
    }

    private var disclaimer: some View {
        OnboardingPage(title: "Antes de empezar",
                       text: "VelaGod es una herramienta de análisis personal. Se basa en una relación histórica con pocos ciclos que puede dejar de cumplirse. No es asesoramiento financiero: las decisiones de inversión son tuyas.") {
            symbol("exclamationmark.shield")
        } extra: {
            Toggle(isOn: $understood) {
                Text("He leído y entiendo que no es asesoramiento financiero")
                    .font(.subheadline)
            }
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
            .sensoryFeedback(.selection, trigger: understood)
        }
    }

    // MARK: - Piezas

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 64, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.tint)
            .frame(height: 116)
            .accessibilityHidden(true)
    }

    private func feature(_ icon: String, _ title: String, _ text: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon).foregroundStyle(.tint).font(.title3)
        }
    }
}

private struct OnboardingPage<Header: View, Extra: View>: View {
    let title: String
    let text: String
    @ViewBuilder var header: Header
    @ViewBuilder var extra: Extra

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header.padding(.top, 48)
                Text(title)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                extra
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 60)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

extension OnboardingPage where Extra == EmptyView {
    init(title: String, text: String, @ViewBuilder header: () -> Header) {
        self.title = title
        self.text = text
        self.header = header()
        self.extra = EmptyView()
    }
}
