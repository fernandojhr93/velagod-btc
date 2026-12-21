import XCTest

/// Recorre todas las pantallas y guarda una captura de cada una.
/// Lo lanza GitHub Actions dos veces (modo claro y oscuro) con la app de antes y la de después del rediseño.
/// Variables (con el prefijo TEST_RUNNER_ al llamar a xcodebuild):
///   CAPTURAS_VERSION  antes | despues
///   CAPTURAS_MODO     claro | oscuro
///   CAPTURAS_DIR      carpeta del Mac donde guardar los PNG (opcional; también van como adjuntos)
final class CapturasUITests: XCTestCase {
    private var counter = 0
    private let env = ProcessInfo.processInfo.environment
    private var prefix: String {
        "\(env["CAPTURAS_VERSION"] ?? "app")-\(env["CAPTURAS_MODO"] ?? "modo")"
    }

    private let tabs = ["¿Compro?", "¿Vendo?", "Señal", "Gráficos", "Histórico"]

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - Recorrido

    @MainActor
    func testCapturas() throws {
        // Pestañas, arriba y tras desplazar. Se relanza la app en cada una porque, al desplazar,
        // la barra de pestañas se minimiza y deja de mostrar las demás.
        var app = XCUIApplication()
        for (i, tab) in tabs.enumerated() {
            app = launch()
            selectTab(tab, in: app)
            snap("\(i + 1)-\(slug(tab))", app)
            scroll(app)
            snap("\(i + 1)-\(slug(tab))-abajo", app)
            scroll(app)
            scroll(app)
            snap("\(i + 1)-\(slug(tab))-final", app)
        }

        // Gráficos: desplazar desde el borde (fuera de los gráficos) y selección táctil.
        app = launch()
        selectTab("Gráficos", in: app)
        scroll(app, x: 0.03)
        snap("4-graficos-borde", app)
        // Desplazar empezando con el dedo sobre un gráfico: no debe quedarse bloqueado.
        app = launch()
        selectTab("Gráficos", in: app)
        let chart = app.descendants(matching: .any)["Gráfico del índice dólar"].firstMatch
        if chart.waitForExistence(timeout: 3) {
            let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.1)
            pause(1.2)
            snap("4-graficos-sobre-grafico", app)
        }
        // Desplazar empezando sobre el texto de ayuda, fuera de gráficos y controles.
        app = launch()
        selectTab("Gráficos", in: app)
        scroll(app, from: 0.45, to: 0.1)
        snap("4-graficos-texto", app)
        app = launch()
        selectTab("Gráficos", in: app)
        let dxyChart = app.descendants(matching: .any)["Gráfico del índice dólar"].firstMatch
        if dxyChart.waitForExistence(timeout: 3) {
            dxyChart.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.68)).tap()
        }
        pause(1)
        snap("4-graficos-seleccion", app)

        // Histórico de ventas.
        app = launch()
        selectTab("Histórico", in: app)
        let ventas = app.buttons["Ventas"]
        if ventas.waitForExistence(timeout: 3) {
            touch(ventas)
            pause(1)
            snap("5-historico-ventas", app)
        }

        // Guía de compra.
        app = launch()
        selectTab("¿Compro?", in: app)
        let guide = app.buttons["¿Cuándo es momento de comprar?"]
        for _ in 0..<8 where !(guide.exists && guide.isHittable) { scroll(app) }
        if guide.exists {
            touch(guide)
            pause(1.5)
            snap("6-guia-compra", app)
        }

        // Menú, ajustes y acerca de.
        for (name, file) in [("Ajustes y avisos", "7-ajustes"), ("Acerca de", "8-acerca-de")] {
            app = launch()
            guard openMenu(app) else { continue }
            snap("7-menu", app)
            let item = app.buttons[name]
            if item.waitForExistence(timeout: 3) {
                touch(item)
                pause(1.5)
                snap(file, app)
                scroll(app)
                snap(file + "-abajo", app)
            }
        }

        // Introducción.
        app = launch(onboarding: true)
        pause(1.5)
        var page = 1
        snap("9-introduccion-\(page)", app)
        while page < 6 {
            let next = app.buttons["Siguiente"]
            guard next.waitForExistence(timeout: 2), next.isHittable else { break }
            touch(next)
            page += 1
            pause(1)
            snap("9-introduccion-\(page)", app)
        }
    }

    // MARK: - Utilidades

    @MainActor
    private func launch(onboarding: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = [
            "-onboardingAccepted", onboarding ? "NO" : "YES",
            "-capturas", "YES",
            "-AppleLanguages", "(es)",
            "-AppleLocale", "es_ES",
        ]
        app.launch()
        if !onboarding {
            _ = tabButton(tabs[0], in: app).waitForExistence(timeout: 20)
            // Da tiempo a que se analicen los datos guardados.
            pause(3)
        }
        return app
    }

    @MainActor
    private func tabButton(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let inBar = app.tabBars.buttons[name]
        return inBar.exists ? inBar : app.buttons[name].firstMatch
    }

    @MainActor
    private func selectTab(_ name: String, in app: XCUIApplication) {
        let button = tabButton(name, in: app)
        if button.waitForExistence(timeout: 5) { touch(button) }
        pause(1.5)
    }

    /// Toca el centro del elemento sin pedir a XCTest que lo desplace hasta verlo
    /// (con la barra de navegación grande, esa petición falla y aborta la prueba).
    @MainActor
    private func touch(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Arrastra hacia arriba como un dedo (más fiable que swipeUp en listas con gráficos).
    @MainActor
    private func scroll(_ app: XCUIApplication, x: CGFloat = 0.5, from: CGFloat = 0.7, to: CGFloat = 0.25) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.1)
        pause(1.2)
    }

    @MainActor
    private func openMenu(_ app: XCUIApplication) -> Bool {
        let menu = app.buttons["menu"]
        if menu.waitForExistence(timeout: 3) {
            touch(menu)
        } else {
            // Versión anterior: el menú es el primer botón de la barra de navegación.
            let first = app.navigationBars.buttons.element(boundBy: 0)
            guard first.waitForExistence(timeout: 3) else { return false }
            touch(first)
        }
        pause(1)
        return true
    }

    @MainActor
    private func snap(_ name: String, _ app: XCUIApplication) {
        counter += 1
        let file = String(format: "%@-%02d-%@", prefix, counter, name)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = file
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = env["CAPTURAS_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(file + ".png")
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url)
        }
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func slug(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
        return folded.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
