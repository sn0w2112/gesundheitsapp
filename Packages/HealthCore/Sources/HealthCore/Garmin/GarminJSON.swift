import Foundation

/// Liest die Antworten der Garmin Personal API.
///
/// Garmin dokumentiert die Antwortformate der Personal API nicht öffentlich (nur die Pfade).
/// Deshalb wird tolerant gelesen: Es werden alle Objekte mit Tagesdatum (`calendarDate`/`summaryDate`)
/// gesucht und darin bekannte Feldnamen (auch verschachtelt). Verändert Garmin ein Format leicht,
/// bleibt eine Kachel leer, statt dass der ganze Abruf scheitert.
public enum GarminJSON {
    public static let dateKeys = ["calendarDate", "summaryDate"]

    public static func parse(_ data: Data) throws -> Any {
        try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// Alle Objekte mit Tagesdatum, in Dokumentreihenfolge. In ein gefundenes Objekt wird nicht weiter
    /// hineingesucht (sonst zählt z. B. `latestWeight` mit eigenem Datum doppelt).
    public static func datedRecords(in json: Any) -> [(day: String, record: [String: Any])] {
        var result: [(String, [String: Any])] = []
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let day = dayString(dict) {
                    result.append((day, dict))
                    return
                }
                for key in dict.keys.sorted() { walk(dict[key]!) }
            } else if let array = node as? [Any] {
                array.forEach(walk)
            }
        }
        walk(json)
        return result
    }

    /// Alle Objekte, die einen bestimmten Schlüssel haben (z. B. `activityId`).
    public static func records(withKey key: String, in json: Any) -> [[String: Any]] {
        var result: [[String: Any]] = []
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if dict[key] != nil {
                    result.append(dict)
                    return
                }
                for k in dict.keys.sorted() { walk(dict[k]!) }
            } else if let array = node as? [Any] {
                array.forEach(walk)
            }
        }
        walk(json)
        return result
    }

    static func dayString(_ dict: [String: Any]) -> String? {
        for key in dateKeys {
            if let value = dict[key] as? String, value.count >= 10 {
                let day = String(value.prefix(10))
                if isDay(day) { return day }
            }
        }
        return nil
    }

    static func isDay(_ s: String) -> Bool {
        let parts = s.split(separator: "-")
        return parts.count == 3 && parts[0].count == 4 && parts[1].count == 2 && parts[2].count == 2
            && parts.allSatisfy { $0.allSatisfy(\.isNumber) }
    }

    /// Erste Zahl zu einem der Schlüssel (Reihenfolge = Priorität), Suche in die Breite bis `maxDepth`.
    /// Arrays werden nicht durchsucht (dort stehen meist Verlaufswerte, nicht der Tageswert).
    public static func number(in dict: [String: Any], keys: [String], maxDepth: Int = 3) -> Double? {
        for key in keys {
            if let found = breadthFirst(dict, maxDepth: maxDepth, { double($0[key]) }) { return found }
        }
        return nil
    }

    public static func string(in dict: [String: Any], keys: [String], maxDepth: Int = 3) -> String? {
        for key in keys {
            if let found = breadthFirst(dict, maxDepth: maxDepth, { ($0[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }) {
                return found
            }
        }
        return nil
    }

    private static func breadthFirst<T>(_ root: [String: Any], maxDepth: Int, _ probe: ([String: Any]) -> T?) -> T? {
        var level: [[String: Any]] = [root]
        var depth = 0
        while !level.isEmpty, depth <= maxDepth {
            for dict in level {
                if let value = probe(dict) { return value }
            }
            level = level.flatMap { dict in dict.keys.sorted().compactMap { dict[$0] as? [String: Any] } }
            depth += 1
        }
        return nil
    }

    /// Zahl aus JSON-Wert (NSNumber, Double, Int oder Zahl als Text). `null` ergibt nil.
    public static func double(_ value: Any?) -> Double? {
        switch value {
        case let v as Double: return v.isFinite ? v : nil
        case let v as Int: return Double(v)
        case let v as NSNumber: return v.doubleValue
        case let v as String: return Double(v)
        default: return nil
        }
    }

    // MARK: - Tagesdatum ↔ Text

    /// "2026-12-04" → Tagesbeginn im angegebenen Kalender.
    public static func date(fromDay day: String, calendar: Calendar) -> Date? {
        let parts = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Tagesbeginn → "2026-12-04".
    public static func dayString(from date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// "2026-12-04 07:30:00" oder "2026-12-04T07:30:00.0" (lokale Zeit) → Datum.
    public static func localDateTime(_ text: String, calendar: Calendar) -> Date? {
        let normalized = text.replacingOccurrences(of: "T", with: " ")
        let pieces = normalized.split(separator: " ")
        guard let dayPart = pieces.first else { return nil }
        let d = dayPart.split(separator: "-").compactMap { Int($0) }
        guard d.count == 3 else { return nil }
        var t: [Int] = [0, 0, 0]
        if pieces.count > 1 {
            let timeParts = pieces[1].split(separator: ":").map { Int(Double($0) ?? 0) }
            for (i, v) in timeParts.prefix(3).enumerated() { t[i] = v }
        }
        return calendar.date(from: DateComponents(year: d[0], month: d[1], day: d[2], hour: t[0], minute: t[1], second: t[2]))
    }
}
