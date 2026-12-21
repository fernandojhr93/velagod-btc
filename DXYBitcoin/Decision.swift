import Foundation

/// Respuesta directa a "¿compro o espero?", derivada de la puntuación del modelo.
/// Es el único veredicto de compra: lo usan "¿Compro?", "Señal" y los avisos.
enum BuyCall: String, Codable, CaseIterable {
    case buy, buyGradually, waitClose, wait

    init(score: Double, buyThreshold: Double) {
        if score >= buyThreshold + 10 { self = .buy }
        else if score >= buyThreshold { self = .buyGradually }
        else if score >= buyThreshold - 10 { self = .waitClose }
        else { self = .wait }
    }

    /// Mayor es mejor para comprar.
    var rank: Int {
        switch self {
        case .wait: return 0
        case .waitClose: return 1
        case .buyGradually: return 2
        case .buy: return 3
        }
    }

    var isBuy: Bool { rank >= BuyCall.buyGradually.rank }

    var headline: String {
        switch self {
        case .buy: return "Compra"
        case .buyGradually: return "Compra poco a poco"
        case .waitClose: return "Espera, se acerca"
        case .wait: return "Espera"
        }
    }

    var oneLiner: String {
        switch self {
        case .buy:
            return "Se dan las condiciones de los grandes suelos de BTC. Buen momento para comprar, repartido en varias compras."
        case .buyGradually:
            return "Zona de compra. Compra en pequeñas cantidades y periódicamente, sin meter todo de golpe."
        case .waitClose:
            return "Todavía no es momento, pero falta poco. Prepárate y vigila los avisos."
        case .wait:
            return "No es momento de comprar según el modelo. Mejor esperar."
        }
    }

    var icon: String {
        switch self {
        case .buy: return "checkmark.seal.fill"
        case .buyGradually: return "cart.fill.badge.plus"
        case .waitClose: return "hourglass"
        case .wait: return "hand.raised.fill"
        }
    }
}

/// Estado de cada pilar de la decisión.
enum PillarStatus {
    case good, partial, bad

    var icon: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .partial: return "circle.lefthalf.filled"
        case .bad: return "xmark.circle.fill"
        }
    }

    var accessibilityText: String {
        switch self {
        case .good: return "A favor"
        case .partial: return "A medias"
        case .bad: return "En contra"
        }
    }
}

struct Pillar: Identifiable, Hashable {
    var id: String { title }
    let title: String
    let detail: String
    let status: PillarStatus
}

/// Una condición concreta del patrón, con el nivel que tiene que romperse.
struct Trigger: Identifiable, Hashable {
    var id: String { title }
    let title: String
    let detail: String
    let ok: Bool
}

/// Puntuaciones en pantalla: se redondean hacia abajo para que "60" signifique de verdad 60 o más
/// (con 59,6 se ve 59 y "Falta 1 punto", nunca "60" con el veredicto de esperar).
enum ScoreText {
    static func display(_ score: Double) -> Int { Int(score.rounded(.down)) }

    /// Puntos que faltan para llegar al umbral (redondeados hacia arriba).
    static func missing(score: Double, threshold: Double) -> Int {
        max(1, Int((threshold - score).rounded(.up)))
    }

    static func missingSentence(score: Double, threshold: Double, zone: String) -> String {
        let n = missing(score: score, threshold: threshold)
        return n == 1
            ? "Falta 1 punto para la zona de \(zone) (\(Int(threshold)))."
            : "Faltan \(n) puntos para la zona de \(zone) (\(Int(threshold)))."
    }
}

/// Todo lo que las pestañas "¿Compro?" y "Señal" y los avisos necesitan saber.
struct Decision {
    let call: BuyCall
    let score: Double
    let threshold: Double
    let pillars: [Pillar]
    let nextStep: String
    /// Plan de acción más detallado para la pestaña "Señal".
    let plan: String
    let triggers: [Trigger]
    let dollarState: DollarState
    let date: Date
    /// La semana todavía no ha cerrado: el veredicto puede cambiar hasta el domingo.
    let isProvisional: Bool

    init?(result: AnalysisResult) {
        guard let row = result.latest, let comps = row.components else { return nil }
        score = comps.total
        threshold = result.params.buyThreshold
        call = BuyCall(score: score, buyThreshold: threshold)
        date = row.date
        dollarState = comps.dollarState
        isProvisional = row.isPartial
        pillars = Decision.pillars(row: row, comps: comps)
        nextStep = Decision.nextStep(call: call, score: score, threshold: threshold, row: row, comps: comps)
        plan = Decision.plan(call: call, comps: comps, row: row)
        triggers = Decision.triggers(row: row)
    }

    var displayScore: Int { ScoreText.display(score) }

    /// Zona de compra con el dólar todavía apretando: el modelo lo permite (BTC muy barato puede sumar
    /// 65 puntos sin ayuda del dólar), pero en 2022 BTC siguió cayendo meses tras una señal así.
    var buyingAgainstDollar: Bool { call.isBuy && dollarState == .squeezing }

    // MARK: - Pilares en lenguaje claro

    private static func pillars(row: AnalysisRow, comps: ScoreComponents) -> [Pillar] {
        var out: [Pillar] = []

        let dollar: (String, PillarStatus) = {
            switch comps.dollarState {
            case .turningAfterRally:
                return ("Ya ha girado a la baja tras una subida fuerte. Es la señal que históricamente ha marcado los suelos de BTC.", .good)
            case .turning:
                return ("Baja, pero sin una subida fuerte previa. Ayuda, aunque es una señal más débil.", .partial)
            case .neutral:
                return ("Sin dirección clara. Ni ayuda ni perjudica.", .partial)
            case .firm:
                return ("Está firme y por encima de su media. Mientras siga así, BTC suele tener el viento en contra.", .bad)
            case .squeezing:
                return ("Sigue subiendo con fuerza. En ciclos anteriores BTC siguió cayendo mientras duró.", .bad)
            }
        }()
        out.append(Pillar(title: "El dólar (DXY)", detail: dollar.0, status: dollar.1))

        let dd = row.btcDrawdown
        let ddText = "BTC está un \(Fmt.pct(dd, signed: false)) por debajo de su máximo (\(Fmt.usd(row.btcATH)))."
        if dd >= 0.5 {
            out.append(Pillar(title: "Precio de BTC", detail: ddText + " Rebajas de suelo de ciclo.", status: .good))
        } else if dd >= 0.3 {
            out.append(Pillar(title: "Precio de BTC", detail: ddText + " Corrección seria, pero los suelos suelen llegar más abajo.", status: .partial))
        } else {
            out.append(Pillar(title: "Precio de BTC", detail: ddText + " Está cerca de máximos: comprar ahora es caro.", status: .bad))
        }

        if let long = row.btcLongSMA {
            let ratio = row.btc / long
            let text = "Cotiza a \(Fmt.num(ratio))x su media de 200 semanas (\(Fmt.usd(long)))."
            let status: PillarStatus = ratio <= 1.2 ? .good : (ratio <= 2 ? .partial : .bad)
            let tail: String
            switch status {
            case .good: tail = " Precio históricamente barato."
            case .partial: tail = " Precio razonable, no de saldo."
            case .bad: tail = " Muy por encima de su valor de largo plazo."
            }
            out.append(Pillar(title: "Valoración", detail: text + tail, status: status))
        }
        return out
    }

    private static func nextStep(call: BuyCall, score: Double, threshold: Double,
                                 row: AnalysisRow, comps: ScoreComponents) -> String {
        let level = row.dxySMA13.map { Fmt.num($0) } ?? "su media de 13 semanas"
        switch call {
        case .buy:
            return "Reparte la compra en 3 o 4 semanas. Dejará de ser momento si la puntuación baja de \(Int(threshold)); te avisaremos."
        case .buyGradually:
            return "Compras pequeñas y regulares (por ejemplo, semanales). Si el dólar sigue cayendo y la puntuación pasa de \(Int(threshold + 10)), será momento de comprar con más decisión."
        case .waitClose, .wait:
            var s = ScoreText.missingSentence(score: score, threshold: threshold, zone: "compra")
            switch comps.dollarState {
            case .squeezing, .firm, .neutral:
                s += " Lo que más acercaría la compra: que el DXY cierre una semana por debajo de \(level) y su media empiece a bajar."
            case .turning, .turningAfterRally:
                s += " El dólar ya acompaña; falta que BTC se abarate más."
            }
            return s
        }
    }

    // MARK: - Pestaña "Señal"

    private static func plan(call: BuyCall, comps: ScoreComponents, row: AnalysisRow) -> String {
        let level = row.dxySMA13.map { Fmt.num($0) } ?? "su media"
        switch call {
        case .buy:
            return "Coinciden el giro del dólar y un BTC muy castigado: es la configuración de los suelos de 2015, 2018-19 y 2022. Zona para comprar con decisión, mejor por tramos (por ejemplo, 3 o 4 compras semanales) que de una vez."
        case .buyGradually:
            if comps.dollarState == .squeezing {
                return "Zona de compra por lo barato que está BTC, pero el dólar todavía aprieta: en 2022 BTC siguió cayendo meses tras una señal así. Compras pequeñas y escalonadas; reforzar cuando el DXY cierre por debajo de \(level)."
            }
            return "Zona de acumulación. Compras escalonadas y moderadas; reforzar si el DXY sigue alejándose de su máximo de 52 semanas."
        case .waitClose:
            if comps.dollarState == .squeezing || comps.dollarState == .firm {
                return "BTC empieza a estar barato, pero el dólar sigue fuerte. Históricamente el suelo llega después del giro del DXY: esperar a un cierre semanal del DXY por debajo de \(level) con su media bajando. Como mucho, compras pequeñas de tanteo."
            }
            return "Cerca de la zona de compra. Vigilar: la señal se activa si BTC cae algo más o si el dólar confirma el giro."
        case .wait:
            if comps.dollarState == .squeezing {
                return "El dólar aprieta (banda roja del gráfico). En los ciclos anteriores BTC siguió cayendo mientras duró. No comprar todavía: el primer aviso será un cierre semanal del DXY por debajo de \(level)."
            }
            return "BTC no está en zona de suelo según este modelo. Esperar."
        }
    }

    private static func triggers(row: AnalysisRow) -> [Trigger] {
        var list: [Trigger] = []
        list.append(Trigger(
            title: "Rally fuerte del dólar en los últimos 9 meses",
            detail: "DXY en 26 semanas: \(Fmt.pct(row.dxyChange26w)). Prepara el escenario del giro.",
            ok: row.recentDollarRally))
        if let sma = row.dxySMA13 {
            let below = row.dxy < sma
            list.append(Trigger(
                title: "DXY por debajo de su media de 13 semanas",
                detail: below
                    ? "DXY \(Fmt.num(row.dxy)), por debajo de su media (\(Fmt.num(sma)))."
                    : "Necesita cerrar la semana por debajo de \(Fmt.num(sma)). Ahora está en \(Fmt.num(row.dxy)), a \(Fmt.pct(sma / row.dxy - 1)) de ese nivel.",
                ok: below))
        }
        list.append(Trigger(
            title: "Media de 13 semanas del DXY bajando",
            detail: row.dxySMA13Falling ? "Pendiente negativa: el giro se confirma." : "Todavía sube o está plana.",
            ok: row.dxySMA13Falling))
        list.append(Trigger(
            title: "BTC al menos un 50 % bajo máximos",
            detail: "Ahora \(Fmt.pct(-row.btcDrawdown)) desde \(Fmt.usd(row.btcATH)). Precio con un 50 % de caída: \(Fmt.usd(row.btcATH * 0.5)).",
            ok: row.btcDrawdown >= 0.5))
        if let long = row.btcLongSMA {
            list.append(Trigger(
                title: "BTC cerca de su media de 200 semanas",
                detail: "Media \(Fmt.usd(long)); zona hasta 1,2x: \(Fmt.usd(long * 1.2)). Ahora \(Fmt.num(row.btc / long))x.",
                ok: row.btc <= long * 1.2))
        }
        return list
    }
}
