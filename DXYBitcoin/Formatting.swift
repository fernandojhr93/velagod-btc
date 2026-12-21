import Foundation

/// Formato de números, precios y fechas. Las fechas de las velas son el lunes a las 00:00 UTC,
/// así que se muestran en UTC: en zonas horarias de América saldrían como el domingo anterior.
enum Fmt {
    nonisolated(unsafe) static var locale: Locale = .autoupdatingCurrent

    private static let utc = TimeZone(identifier: "UTC")!

    static func usd(_ v: Double) -> String {
        v.formatted(.currency(code: "USD").precision(.fractionLength(0)).locale(locale))
    }

    static func num(_ v: Double, _ decimals: Int = 2) -> String {
        v.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
    }

    /// Porcentaje con signo "+" si es positivo. Sin dato: "sin datos".
    static func pct(_ v: Double?, signed: Bool = true) -> String {
        guard let v else { return "sin datos" }
        let s = v.formatted(.percent.precision(.fractionLength(1)).locale(locale))
        return signed && v > 0 ? "+" + s : s
    }

    /// Fecha de una vela semanal ("21 dic 2026").
    static func date(_ d: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        style.timeZone = utc
        style.locale = locale
        return d.formatted(style)
    }

    /// Antigüedad de una descarga ("hace 5 minutos").
    static func relative(_ d: Date) -> String {
        // Nunca en futuro: si el reloj del sistema va por detrás de la fecha guardada, se muestra "ahora".
        Swift.min(d, Date()).formatted(.relative(presentation: .named).locale(locale))
    }

    /// Miles de millones de USD expresados en billones (10^12), por ejemplo "6,15 bill. $".
    static func trillions(_ billions: Double) -> String {
        "\(num(billions / 1_000)) bill. $"
    }

    /// Etiqueta corta del eje de BTC: 500, 1,5k, 20k, 100k.
    static func shortBTC(_ v: Double) -> String {
        if v >= 1000 {
            return (v / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + "k"
        }
        if v >= 1 { return v.rounded().formatted(.number.precision(.fractionLength(0)).locale(locale)) }
        return num(v, 2)
    }
}
