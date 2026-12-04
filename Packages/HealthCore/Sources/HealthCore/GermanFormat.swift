import Foundation

/// Deutsche Zahlenformate, unabhängig von der Systemsprache (damit Tests stabil sind).
public enum GermanFormat {
    public static func decimal(_ value: Double, fractionDigits: Int = 1) -> String {
        String(format: "%.\(fractionDigits)f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// Mit Vorzeichen, z. B. „−0,6“ oder „+1,2“. Gerundet null ergibt „±0,0“.
    public static func signedDecimal(_ value: Double, fractionDigits: Int = 1) -> String {
        let magnitude = decimal(abs(value), fractionDigits: fractionDigits)
        if magnitude == decimal(0, fractionDigits: fractionDigits) { return "±" + magnitude }
        return (value < 0 ? "−" : "+") + magnitude
    }

    /// Ganzzahl mit Tausenderpunkt, z. B. „8.000“.
    public static func integer(_ value: Int) -> String {
        var grouped = ""
        for (index, digit) in String(abs(value)).reversed().enumerated() {
            if index > 0 && index % 3 == 0 { grouped.append(".") }
            grouped.append(digit)
        }
        return (value < 0 ? "−" : "") + String(grouped.reversed())
    }

    public static func signedInteger(_ value: Int) -> String {
        value == 0 ? "±0" : (value < 0 ? "−" : "+") + integer(abs(value))
    }

    /// Dauer als „7:30 h“ (auf Minuten gerundet).
    public static func hoursMinutes(seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded())
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60) + " h"
    }

    public static func liters(milliliters: Int) -> String {
        decimal(Double(milliliters) / 1000) + " l"
    }
}
