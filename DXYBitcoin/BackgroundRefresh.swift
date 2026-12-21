import BackgroundTasks
import Foundation
import UserNotifications

/// Actualización en segundo plano (Background App Refresh). iOS decide el momento exacto;
/// se pide como mínimo cada 2 horas. Usa el mismo almacén que la app abierta, así que nunca hay
/// dos descargas ni dos evaluaciones de avisos a la vez.
enum BackgroundRefresh {
    static let taskID = "dxybitcoin.refresh"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Muestra los avisos también con la app abierta y abre la pestaña adecuada al tocarlos.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let sell = response.notification.request.content.userInfo["tab"] as? String == AppTab.sell.rawValue
        await MainActor.run { AppRouter.shared.tab = sell ? .sell : .buy }
    }
}

/// Envía los avisos que decide `NotificationPolicy`. Todo ocurre en el hilo principal y sin esperas
/// entre leer y guardar el estado, así que dos comprobaciones simultáneas no pueden duplicar un aviso.
@MainActor
enum SignalNotifier {
    private static let stateKey = "notifier.state.v2"
    private static let legacyCallKey = "notifier.lastCall"
    private static let legacySellCallKey = "notifier.lastSellCall"
    private static let legacyStateKey = "notifier.lastDollarState"
    private static let legacySentKey = "notifier.sentDates"
    private static let legacyLastSentKey = "notifier.lastSent"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Último aviso enviado (título y fecha), para mostrarlo en Ajustes.
    static var lastSent: (title: String, date: Date)? {
        let s = loadState()
        guard let t = s.lastTitle, let d = s.lastDate else { return nil }
        return (t, d)
    }

    static func evaluate(_ result: AnalysisResult) async {
        let status = await authorizationStatus()
        let authorized = status == .authorized || status == .provisional || status == .ephemeral
        // Sección sin esperas: leer, decidir y guardar de una vez.
        var state = loadState()
        let notices = NotificationPolicy.evaluate(result, state: &state, authorized: authorized, now: Date())
        saveState(state)
        for n in notices {
            await notify(title: n.title, body: n.body, tab: n.event.opensSellTab ? .sell : .buy)
        }
    }

    static func rebaseline(_ result: AnalysisResult) {
        var state = loadState()
        NotificationPolicy.rebaseline(result, state: &state)
        saveState(state)
    }

    /// Aviso de prueba, con unos segundos de retraso para poder salir de la app y verlo.
    static func sendTest() async {
        await notify(title: "Aviso de prueba de VelaGod",
                     body: "Los avisos funcionan. Te escribiremos cuando cambie el veredicto de compra o de venta.",
                     tab: .buy, delay: 5)
    }

    // MARK: - Estado

    private static func loadState() -> NotifierState {
        let d = UserDefaults.standard
        if let data = d.data(forKey: stateKey), let s = try? JSONDecoder().decode(NotifierState.self, from: data) {
            return s
        }
        // Migración desde la versión anterior.
        var s = NotifierState()
        s.buyCall = d.string(forKey: legacyCallKey).flatMap(BuyCall.init(rawValue:))
        s.sellCall = d.string(forKey: legacySellCallKey).flatMap(SellCall.init(rawValue:))
        s.dollarState = d.string(forKey: legacyStateKey).flatMap(DollarState.init(rawValue:))
        if let sent = d.dictionary(forKey: legacySentKey) as? [String: Double] {
            for (k, v) in sent {
                if let e = NotificationEvent(rawValue: k) { s.sent[e] = Date(timeIntervalSince1970: v) }
            }
        }
        if let last = d.dictionary(forKey: legacyLastSentKey), let t = last["title"] as? String, let ts = last["date"] as? Double {
            s.lastTitle = t
            s.lastDate = Date(timeIntervalSince1970: ts)
        }
        return s
    }

    private static func saveState(_ s: NotifierState) {
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: stateKey) }
    }

    private static func notify(title: String, body: String, tab: AppTab, delay: TimeInterval? = nil) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["tab": tab.rawValue]
        let trigger = delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
