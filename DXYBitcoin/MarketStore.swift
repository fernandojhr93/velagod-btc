import Foundation
import Network
import Observation

@MainActor
@Observable
final class MarketStore {
    private(set) var result: AnalysisResult?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var lastUpdated: Date?
    private(set) var isOnline = true
    private(set) var params: EngineParams
    /// La última descarga tuvo que completar los datos con el BCE o Coinbase.
    private(set) var usesAlternativeSource = false
    /// Cuenta las descargas correctas (para la respuesta háptica).
    private(set) var successfulLoads = 0

    /// Antigüedad máxima de los datos antes de volver a descargar.
    static let maxAge: TimeInterval = 10 * 60

    /// Modo para las capturas y las pruebas: usa solo la caché, sin red ni avisos.
    static let offlineDemo = ProcessInfo.processInfo.arguments.contains("-capturas")
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    @ObservationIgnored private var payload: MarketCache.Payload?
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var lastLoadFailed = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private let updater: MarketUpdater

    init(updater: MarketUpdater = .live) {
        self.updater = updater
        params = EngineParams.stored()
        if let cached = MarketCache.load() {
            apply(cached)
        }
        if !Self.offlineDemo { startNetworkMonitor() }
    }

    var isStale: Bool {
        guard let d = lastUpdated else { return true }
        return Date().timeIntervalSince(d) > Self.maxAge
    }

    /// Descarga de Internet. Si ya hay una descarga en marcha, espera a que termine en vez de lanzar otra.
    func load() async {
        guard !Self.offlineDemo else { return }
        if let loadTask {
            await loadTask.value
            return
        }
        let task = Task { await performLoad() }
        loadTask = task
        await task.value
        loadTask = nil
    }

    /// Descarga solo si los datos tienen más de `maxAge`.
    func refreshIfStale() async {
        if isStale { await load() }
    }

    func updateParams(_ new: EngineParams) {
        guard new != params else { return }
        params = new
        params.save()
        recompute()
        // Cambiar los umbrales no es una novedad del mercado: no debe generar avisos.
        if let result { SignalNotifier.rebaseline(result) }
    }

    private func performLoad() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await updater.fetch(previous: payload ?? MarketCache.load())
            MarketCache.save(fresh)
            apply(fresh)
            lastLoadFailed = false
            errorMessage = nil
            successfulLoads += 1
            if let result { await SignalNotifier.evaluate(result) }
        } catch is CancellationError {
            return
        } catch {
            lastLoadFailed = true
            errorMessage = result == nil
                ? "No se pudieron descargar los datos. \(spanishDescription(error))"
                : "No se pudo actualizar. Se muestran los datos guardados. \(spanishDescription(error))"
        }
    }

    private func apply(_ p: MarketCache.Payload) {
        payload = p
        lastUpdated = p.fetchedAt
        usesAlternativeSource = p.usesAlternativeSource
        recompute()
    }

    private func recompute() {
        guard let payload else { return }
        result = MarketUpdater.analyze(payload, params: params)
    }

    // MARK: - Conectividad

    private func startNetworkMonitor() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.connectivityChanged(online) }
        }
        monitor.start(queue: DispatchQueue(label: "velagod.network"))
    }

    private func connectivityChanged(_ online: Bool) {
        let recovered = online && !isOnline
        isOnline = online
        // Al recuperar la conexión, reintenta si la última descarga falló o los datos son viejos.
        if recovered && (lastLoadFailed || isStale) {
            Task { await load() }
        }
    }
}
