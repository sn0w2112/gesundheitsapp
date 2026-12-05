import Foundation

/// Mahlzeit, für die der Wochenplan Rezepte vorsieht. Frühstück und Snacks plant die App nicht,
/// sie gehen als typischer Wert aus dem Küchenprofil in das Budget ein.
public enum MealSlot: String, Sendable, CaseIterable, Codable, Comparable {
    case lunch, dinner

    public var displayName: String {
        switch self {
        case .lunch: return "Mittag"
        case .dinner: return "Abend"
        }
    }

    /// Entsprechung im Ernährungstagebuch (Schritt 6).
    public var meal: Meal {
        switch self {
        case .lunch: return .lunch
        case .dinner: return .dinner
        }
    }

    public static func < (lhs: MealSlot, rhs: MealSlot) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// Ein Rezept. Mengen gelten für `servings` Portionen; `portionWeightG` ist das Gewicht einer fertigen Portion,
/// damit Sebastian seine Portion abwiegen und im Tagebuch erfassen kann.
public struct Recipe: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    /// Kurzname aus der Importdatei (z. B. „linsen-dal“). Der Wochenplan verweist darüber auf Rezepte.
    public var key: String
    public var title: String
    public var servings: Int
    public var portionWeightG: Double?
    public var meals: Set<MealSlot>
    public var prepMinutes: Int?
    public var tags: [String]
    public var ingredients: [RecipeIngredient]
    public var steps: [String]
    public var sourceURL: String?
    public var notes: String?
    /// Nährwerte je Portion, wie Claude sie im Chat geschätzt hat. Dient nur als Ersatz, solange die
    /// Lebensmitteldatenbank nicht alle Zutaten kennt.
    public var estimatedPerServing: Nutrients?
    public var importedAt: Date

    public init(id: UUID = UUID(), key: String, title: String, servings: Int, portionWeightG: Double? = nil,
                meals: Set<MealSlot> = [.lunch, .dinner], prepMinutes: Int? = nil, tags: [String] = [],
                ingredients: [RecipeIngredient], steps: [String] = [], sourceURL: String? = nil, notes: String? = nil,
                estimatedPerServing: Nutrients? = nil, importedAt: Date = Date()) {
        self.id = id
        self.key = key
        self.title = title
        self.servings = servings
        self.portionWeightG = portionWeightG
        self.meals = meals
        self.prepMinutes = prepMinutes
        self.tags = tags
        self.ingredients = ingredients
        self.steps = steps
        self.sourceURL = sourceURL
        self.notes = notes
        self.estimatedPerServing = estimatedPerServing
        self.importedAt = importedAt
    }

    /// Rohgewicht aller Pflichtzutaten (ohne optionale).
    public var totalIngredientGrams: Double {
        ingredients.filter { !$0.isOptional }.reduce(0) { $0 + $1.grams }
    }

    /// Gewicht einer Portion: Angabe aus dem Rezept, sonst Rohgewicht ÷ Portionen (Näherung, Garverluste fehlen).
    public var effectivePortionWeightG: Double {
        portionWeightG ?? totalIngredientGrams / Double(max(servings, 1))
    }
}

public struct RecipeIngredient: Sendable, Equatable, Codable {
    public var name: String
    /// Menge wie im Rezept (z. B. 2 „Stück“); `nil`, wenn nur Gramm angegeben sind.
    public var amount: Double?
    public var unit: String?
    /// Gewicht in Gramm (bei Flüssigkeiten ml ≈ g). Grundlage für Nährwerte.
    public var grams: Double
    /// BLS-Code, falls Claude ihn kennt. Sonst ordnet die App über den Namen zu.
    public var blsCode: String?
    public var category: ShoppingCategory
    public var isOptional: Bool
    /// Vorrat (Salz, Öl, Gewürze): erscheint auf der Einkaufsliste nur unter „Vorrat prüfen“.
    public var isPantry: Bool

    public init(name: String, amount: Double? = nil, unit: String? = nil, grams: Double, blsCode: String? = nil,
                category: ShoppingCategory = .other, isOptional: Bool = false, isPantry: Bool = false) {
        self.name = name
        self.amount = amount
        self.unit = unit
        self.grams = grams
        self.blsCode = blsCode
        self.category = category
        self.isOptional = isOptional
        self.isPantry = isPantry
    }

    /// Anzeige, z. B. „2 Stück Zwiebeln (≈ 160 g)“ oder „400 g Kichererbsen“.
    public var displayText: String {
        let gramsText = GermanFormat.decimal(grams, fractionDigits: 0) + " g"
        guard let amount, let unit, !IngredientUnit.isWeight(unit) else { return "\(gramsText) \(name)" }
        return "\(ShoppingList.formatAmount(amount)) \(unit) \(name) (≈ \(gramsText))"
    }
}

/// Abteilungen im Supermarkt, in dieser Reihenfolge auf der Einkaufsliste.
public enum ShoppingCategory: String, Sendable, CaseIterable, Codable {
    case produce, bakery, dairy, meatFish, dry, canned, frozen, spices, drinks, other

    public var displayName: String {
        switch self {
        case .produce: return "Obst & Gemüse"
        case .bakery: return "Brot & Backwaren"
        case .dairy: return "Kühlregal & Milchprodukte"
        case .meatFish: return "Fleisch & Fisch"
        case .dry: return "Nudeln, Reis & Trockenware"
        case .canned: return "Konserven & Gläser"
        case .frozen: return "Tiefkühl"
        case .spices: return "Gewürze, Öl & Saucen"
        case .drinks: return "Getränke"
        case .other: return "Sonstiges"
        }
    }
}

/// Einheiten, die als Gewicht bzw. Volumen gelten (dann wird in Gramm gerechnet).
enum IngredientUnit {
    static func isWeight(_ unit: String) -> Bool {
        ["g", "gramm", "kg", "ml", "l"].contains(unit.lowercased().trimmingCharacters(in: .whitespaces))
    }
}
