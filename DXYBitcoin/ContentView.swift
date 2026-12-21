import SwiftUI

enum AppTab: String, Hashable {
    case buy, sell, signal, charts, history
}

/// Pestaña seleccionada; la cambian también los avisos al tocarlos.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var tab: AppTab = .buy
}

struct ContentView: View {
    @Environment(MarketStore.self) private var store
    @Environment(AppRouter.self) private var router
    @AppStorage(Onboarding.acceptedKey) private var onboardingAccepted = false

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("¿Compro?", systemImage: "checkmark.seal", value: AppTab.buy) {
                NavigationStack { DecisionView() }
            }
            Tab("¿Vendo?", systemImage: "chart.line.downtrend.xyaxis", value: AppTab.sell) {
                NavigationStack { SellView() }
            }
            Tab("Señal", systemImage: "scope", value: AppTab.signal) {
                NavigationStack { SignalView() }
            }
            Tab("Gráficos", systemImage: "chart.xyaxis.line", value: AppTab.charts) {
                NavigationStack { ChartsView() }
            }
            Tab("Histórico", systemImage: "clock.arrow.circlepath", value: AppTab.history) {
                NavigationStack { HistoryView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .overlay {
            if store.result == nil {
                if let msg = store.errorMessage, !store.isLoading {
                    ContentUnavailableView {
                        Label("Sin datos", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(msg)
                    } actions: {
                        Button("Reintentar") { Task { await store.load() } }
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                    }
                    .background(Color(.systemGroupedBackground))
                } else {
                    ProgressView("Descargando dólar, liquidez y Bitcoin…")
                        .controlSize(.large)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemGroupedBackground))
                }
            }
        }
        .sensoryFeedback(.success, trigger: store.successfulLoads)
        .sensoryFeedback(trigger: store.errorMessage) { _, new in new == nil ? nil : .error }
        .fullScreenCover(isPresented: Binding(get: { !onboardingAccepted }, set: { _ in })) {
            OnboardingView { onboardingAccepted = true }
        }
    }
}

/// Barra de herramientas común: refrescar y menú (ajustes, introducción, acerca de).
/// Son controles del sistema, así que iOS los dibuja con Liquid Glass.
struct CommonToolbar: ViewModifier {
    @Environment(MarketStore.self) private var store
    @AppStorage(Onboarding.acceptedKey) private var onboardingAccepted = false
    @State private var showSettings = false
    @State private var showAbout = false

    func body(content: Content) -> some View {
        content
            .navigationSubtitle(subtitle)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if store.isLoading {
                        ProgressView()
                    } else {
                        Button { Task { await store.load() } } label: {
                            Label("Actualizar", systemImage: "arrow.clockwise")
                        }
                    }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showSettings = true } label: { Label("Ajustes y avisos", systemImage: "gearshape") }
                        Button { onboardingAccepted = false } label: { Label("Ver introducción", systemImage: "sparkles") }
                        Button { showAbout = true } label: { Label("Acerca de", systemImage: "info.circle") }
                    } label: {
                        Label("Más opciones", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("menu")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView().environment(store) }
            .sheet(isPresented: $showAbout) { AboutView() }
    }

    private var subtitle: String {
        guard let d = store.lastUpdated else { return "" }
        return "Actualizado \(Fmt.relative(d))"
    }
}

extension View {
    func commonToolbar() -> some View { modifier(CommonToolbar()) }
}
