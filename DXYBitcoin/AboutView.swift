import SwiftUI

/// Datos del creador. Cambia aquí el nombre o los enlaces si lo necesitas.
enum AppInfo {
    static let creatorName = "Fernando"
    static let creatorHandle = "fernandojhr93"
    static let repoURL = URL(string: "https://github.com/fernandojhr93/velagod-btc")!
    static let profileURL = URL(string: "https://github.com/fernandojhr93")!

    static var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 10) {
                        Image("AppLogo")
                            .resizable()
                            .frame(width: 96, height: 96)
                            .clipShape(.rect(cornerRadius: 22, style: .continuous))
                            .accessibilityHidden(true)
                        Text("VelaGod").font(.title.bold())
                        Text("Versión \(AppInfo.version)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section("Creador") {
                    LabeledContent {
                        EmptyView()
                    } label: {
                        Label {
                            Text(AppInfo.creatorName)
                            Text("@\(AppInfo.creatorHandle) en GitHub")
                        } icon: {
                            Image(systemName: "person.crop.circle.fill").foregroundStyle(.tint).font(.title)
                        }
                    }
                    Text("App diseñada y desarrollada por \(AppInfo.creatorName) para seguir la relación entre el dólar, la liquidez y Bitcoin, y detectar buenos momentos de compra y de venta.")
                    Link(destination: AppInfo.profileURL) {
                        Label("Perfil de GitHub", systemImage: "arrow.up.right.square")
                    }
                }

                Section {
                    Text("Reproduce los gráficos DXY frente a Bitcoin popularizados por @GustavoBolsa y @MengerMindOpnr y convierte el patrón en señales semanales de compra y de venta, con precios de venta recomendados.")
                    LabeledContent("Datos", value: "Yahoo Finance y FRED (Fed)")
                    LabeledContent("Respaldo", value: "BCE (Frankfurter) y Coinbase")
                    LabeledContent("Frecuencia", value: "Velas semanales")
                    Link(destination: AppInfo.repoURL) {
                        Label("Código fuente", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                } header: {
                    Text("Sobre la app")
                } footer: {
                    Text("No es asesoramiento financiero. Las decisiones de inversión son responsabilidad de cada usuario.")
                }
            }
            .navigationTitle("Acerca de")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar", systemImage: "xmark", role: .close) { dismiss() }
                }
            }
        }
    }
}
