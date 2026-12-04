import Foundation

/// Lokale Lebensmitteldatenbank aus dem Bundeslebensmittelschlüssel 4.0.
///
/// Quelle: Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0. Karlsruhe.
/// DOI 10.25826/Data20251217-134202-0, Lizenz CC BY 4.0. Werte je 100 g essbarer Anteil.
/// Die App enthält einen Auszug (Code, Name, kcal, Eiweiß, Kohlenhydrate, Fett, Ballaststoffe) als CSV,
/// erzeugt mit `Scripts/bls_to_csv.py`.
public struct BLSDatabase: FoodMatching {
    public static let attribution = "Nährwerte: Bundeslebensmittelschlüssel 4.0, Max Rubner-Institut (2025), CC BY 4.0, DOI 10.25826/Data20251217-134202-0"

    public let foods: [FoodItem]
    private let byCode: [String: FoodItem]
    private let searchKeys: [String]
    /// Gleicher Schlüssel ohne Leerzeichen, damit „Haferflocken“ auch „Hafer Flocken“ findet.
    private let compactKeys: [String]

    public init(foods: [FoodItem]) {
        self.foods = foods
        var byCode: [String: FoodItem] = [:]
        for food in foods { if case let .bls(code) = food.source { byCode[code] = food } }
        self.byCode = byCode
        self.searchKeys = foods.map { Self.normalize($0.name) }
        self.compactKeys = searchKeys.map { $0.replacingOccurrences(of: " ", with: "") }
    }

    /// Liest die mitgelieferte CSV: `code;name;kcal;protein;carbs;fat;fiber`, Dezimalpunkt, leer = unbekannt.
    /// Zeilen ohne kcal oder Eiweiß werden übersprungen.
    public init(csv: String) {
        var foods: [FoodItem] = []
        for (index, line) in csv.split(whereSeparator: \.isNewline).enumerated() {
            if index == 0 && line.hasPrefix("code;") { continue }
            let fields = line.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 4 else { continue }
            func number(_ i: Int) -> Double? { i < fields.count ? Double(fields[i].trimmingCharacters(in: .whitespaces)) : nil }
            guard let kcal = number(2), let protein = number(3) else { continue }
            let code = fields[0].trimmingCharacters(in: .whitespaces)
            foods.append(FoodItem(
                id: Self.stableID(for: code), name: fields[1], source: .bls(code: code),
                per100g: Nutrients(kcal: kcal, proteinG: protein, carbsG: number(4), fatG: number(5), fiberG: number(6))
            ))
        }
        self.init(foods: foods)
    }

    /// Gleicher BLS-Code → gleiche ID, damit Favoriten auch nach einem Update der Tabelle gültig bleiben.
    static func stableID(for code: String) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        for (i, byte) in Array("bls:\(code)".utf8).enumerated() { bytes[i % 16] = bytes[i % 16] &* 31 &+ byte }
        bytes[6] = (bytes[6] & 0x0F) | 0x80
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    public func food(blsCode: String) -> FoodItem? { byCode[blsCode.trimmingCharacters(in: .whitespaces)] }

    public func match(name: String) -> FoodItem? { search(name, limit: 1).first }

    /// Suche über alle Wörter der Anfrage (Groß-/Kleinschreibung und Umlaute egal).
    /// Reihenfolge: Name beginnt mit der Anfrage, dann erstes Wort passt, dann kürzere Namen (meist das Grundlebensmittel).
    public func search(_ query: String, limit: Int = 30) -> [FoodItem] {
        let tokens = Self.normalize(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return [] }
        let full = tokens.joined(separator: " ")
        var hits: [(score: Int, length: Int, index: Int)] = []
        for (index, key) in searchKeys.enumerated() where tokens.allSatisfy({ key.contains($0) || compactKeys[index].contains($0) }) {
            var score = 0
            if compactKeys[index] == tokens.joined() { score += 8 }
            if key.hasPrefix(full) || compactKeys[index].hasPrefix(tokens.joined()) { score += 4 }
            if key.split(separator: " ").first.map({ $0.hasPrefix(tokens[0]) }) == true { score += 2 }
            if tokens.allSatisfy({ t in key.split(separator: " ").contains { $0 == Substring(t) } }) { score += 1 }
            hits.append((score, key.count, index))
        }
        hits.sort { $0.score != $1.score ? $0.score > $1.score : ($0.length != $1.length ? $0.length < $1.length : $0.index < $1.index) }
        return hits.prefix(limit).map { foods[$0.index] }
    }

    static func normalize(_ text: String) -> String {
        let folded = text.lowercased()
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "de_DE"))
        let cleaned = folded.map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }
}
