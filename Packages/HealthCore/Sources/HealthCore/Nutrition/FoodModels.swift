import Foundation

/// Nährwerte je 100 g (bzw. 100 ml). Nur kcal und Eiweiß sind Pflicht, weil die Auswertung genau diese beiden prüft.
public struct Nutrients: Sendable, Equatable, Codable {
    public var kcal: Double
    public var proteinG: Double
    public var carbsG: Double?
    public var fatG: Double?
    public var fiberG: Double?

    public init(kcal: Double, proteinG: Double, carbsG: Double? = nil, fatG: Double? = nil, fiberG: Double? = nil) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
    }

    public static let zero = Nutrients(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, fiberG: 0)

    /// Werte für `grams`, wenn `self` je 100 g gilt.
    public func scaled(toGrams grams: Double) -> Nutrients {
        multiplied(by: grams / 100)
    }

    public func multiplied(by factor: Double) -> Nutrients {
        Nutrients(kcal: kcal * factor, proteinG: proteinG * factor,
                  carbsG: carbsG.map { $0 * factor }, fatG: fatG.map { $0 * factor }, fiberG: fiberG.map { $0 * factor })
    }

    /// Summe; ein optionaler Wert bleibt nur erhalten, wenn ihn beide Seiten haben.
    public static func + (lhs: Nutrients, rhs: Nutrients) -> Nutrients {
        func add(_ a: Double?, _ b: Double?) -> Double? { a.flatMap { a in b.map { a + $0 } } }
        return Nutrients(kcal: lhs.kcal + rhs.kcal, proteinG: lhs.proteinG + rhs.proteinG,
                         carbsG: add(lhs.carbsG, rhs.carbsG), fatG: add(lhs.fatG, rhs.fatG), fiberG: add(lhs.fiberG, rhs.fiberG))
    }
}

/// Herkunft der Nährwerte.
public enum FoodSource: Sendable, Equatable, Codable {
    /// Bundeslebensmittelschlüssel 4.0 (Max Rubner-Institut), mit BLS-Code.
    case bls(code: String)
    /// Open Food Facts, mit Barcode.
    case openFoodFacts(barcode: String)
    /// Von Hand eingegeben (z. B. von der Packung).
    case manual
    /// Portion eines Rezepts.
    case recipe(id: UUID)

    public var displayName: String {
        switch self {
        case .bls: return "BLS 4.0"
        case .openFoodFacts: return "Open Food Facts"
        case .manual: return "Eigene Angabe"
        case .recipe: return "Rezept"
        }
    }
}

/// Ein Lebensmittel mit Nährwerten je 100 g und optionaler Standardportion (z. B. „1 Becher = 150 g“).
public struct FoodItem: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var brand: String?
    public var source: FoodSource
    public var per100g: Nutrients
    public var defaultPortion: Portion?

    public struct Portion: Sendable, Equatable, Codable {
        public var label: String
        public var grams: Double

        public init(label: String, grams: Double) {
            self.label = label
            self.grams = grams
        }
    }

    public init(id: UUID = UUID(), name: String, brand: String? = nil, source: FoodSource, per100g: Nutrients, defaultPortion: Portion? = nil) {
        self.id = id
        self.name = name
        self.brand = brand
        self.source = source
        self.per100g = per100g
        self.defaultPortion = defaultPortion
    }

    public var displayName: String {
        guard let brand, !brand.trimmingCharacters(in: .whitespaces).isEmpty else { return name }
        return "\(name) (\(brand))"
    }
}

public enum Meal: String, Sendable, CaseIterable, Codable {
    case breakfast, lunch, dinner, snack

    public var displayName: String {
        switch self {
        case .breakfast: return "Frühstück"
        case .lunch: return "Mittag"
        case .dinner: return "Abend"
        case .snack: return "Snacks"
        }
    }

    /// Vorschlag nach Uhrzeit, damit beim Erfassen selten umgestellt werden muss.
    public static func suggested(at date: Date, calendar: Calendar = .germanWeek) -> Meal {
        switch calendar.component(.hour, from: date) {
        case 4..<10: return .breakfast
        case 11..<15: return .lunch
        case 17..<22: return .dinner
        default: return .snack
        }
    }
}

/// Ein Eintrag im Ernährungstagebuch. Speichert Name und Nährwerte als Kopie, damit spätere Änderungen
/// am Favoriten oder Rezept vergangene Tage nicht verändern.
public struct FoodLogItem: Sendable, Equatable, Identifiable {
    public var id: UUID
    /// Tagesbeginn.
    public var day: Date
    public var meal: Meal
    public var name: String
    public var grams: Double
    public var per100g: Nutrients
    public var source: FoodSource

    public init(id: UUID = UUID(), day: Date, meal: Meal, name: String, grams: Double, per100g: Nutrients, source: FoodSource) {
        self.id = id
        self.day = day
        self.meal = meal
        self.name = name
        self.grams = grams
        self.per100g = per100g
        self.source = source
    }

    public init(food: FoodItem, grams: Double, day: Date, meal: Meal) {
        self.init(day: day, meal: meal, name: food.displayName, grams: grams, per100g: food.per100g, source: food.source)
    }

    public var nutrients: Nutrients { per100g.scaled(toGrams: grams) }
}

public extension Array where Element == FoodLogItem {
    var totalNutrients: Nutrients { reduce(.zero) { $0 + $1.nutrients } }
}
