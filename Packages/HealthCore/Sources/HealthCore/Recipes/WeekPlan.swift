import Foundation

/// Ein Wochenplan (Mittag und Abend, Montag bis Sonntag).
public struct WeekPlan: Sendable, Equatable, Codable {
    /// Erster Tag (Tagesbeginn).
    public var startDate: Date
    public var meals: [PlannedMeal]

    public init(startDate: Date, meals: [PlannedMeal]) {
        self.startDate = startDate
        self.meals = meals.sorted()
    }

    public func days(calendar: Calendar = .germanWeek) -> [Date] {
        (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: startDate) }
    }

    public func meal(on day: Date, slot: MealSlot, calendar: Calendar = .germanWeek) -> PlannedMeal? {
        meals.first { calendar.isDate($0.date, inSameDayAs: day) && $0.slot == slot }
    }
}

public struct PlannedMeal: Sendable, Equatable, Codable, Identifiable, Comparable {
    public var id: UUID
    public var date: Date
    public var slot: MealSlot
    public var recipeID: UUID
    /// Portionen, die gekocht werden. `nil`: Standard aus dem Küchenprofil für diese Mahlzeit.
    public var portions: Double?
    /// Sebastians Portion in Gramm (fertig). `nil`: eine Portion laut Rezept.
    public var myPortionG: Double?
    public var note: String?

    public init(id: UUID = UUID(), date: Date, slot: MealSlot, recipeID: UUID, portions: Double? = nil, myPortionG: Double? = nil, note: String? = nil) {
        self.id = id
        self.date = date
        self.slot = slot
        self.recipeID = recipeID
        self.portions = portions
        self.myPortionG = myPortionG
        self.note = note
    }

    public static func < (lhs: PlannedMeal, rhs: PlannedMeal) -> Bool {
        lhs.date == rhs.date ? lhs.slot < rhs.slot : lhs.date < rhs.date
    }

    public func portions(profile: KitchenProfile) -> Double {
        portions ?? profile.defaultPortions(for: slot)
    }
}

// MARK: - Nährwerte

/// Nährwerte eines Rezepts: aus der Lebensmitteldatenbank, wo möglich, sonst Claudes Schätzung.
public struct RecipeNutrition: Sendable, Equatable {
    /// Je Portion laut Rezept.
    public var perServing: Nutrients
    /// Je 100 g fertiges Gericht (über das Portionsgewicht).
    public var per100g: Nutrients
    public var basis: Basis
    /// Zutaten ohne Treffer in der Datenbank.
    public var unmatched: [String]

    public enum Basis: Sendable, Equatable {
        /// Alle Pflichtzutaten aus der Datenbank.
        case database
        /// Teilweise Datenbank; fehlende Zutaten anteilig aus Claudes Schätzung ergänzt.
        case mixed
        /// Nur Claudes Schätzung aus der Importdatei.
        case estimate

        public var displayName: String {
            switch self {
            case .database: return "berechnet (Lebensmitteldatenbank)"
            case .mixed: return "teilweise geschätzt"
            case .estimate: return "Schätzung aus dem Chat"
            }
        }
    }

    /// Berechnet die Nährwerte. `lookup` ordnet eine Zutat einem Lebensmittel zu (BLS-Code, sonst Name),
    /// in der App über `FoodMatching` aus Schritt 6. Liefert `nil`, wenn weder Datenbank noch Schätzung reichen.
    public static func calculate(_ recipe: Recipe, lookup: (RecipeIngredient) -> FoodItem?) -> RecipeNutrition? {
        let servings = Double(max(recipe.servings, 1))
        let required = recipe.ingredients.filter { !$0.isOptional }
        var total = Nutrients.zero
        var unmatched: [String] = []
        var matchedGrams = 0.0
        for ingredient in required {
            if let food = lookup(ingredient) {
                total = total + food.per100g.scaled(toGrams: ingredient.grams)
                matchedGrams += ingredient.grams
            } else {
                unmatched.append(ingredient.name)
            }
        }
        let totalGrams = recipe.totalIngredientGrams
        let basis: Basis
        let perServing: Nutrients
        if unmatched.isEmpty && !required.isEmpty {
            basis = .database
            perServing = total.multiplied(by: 1 / servings)
        } else if let estimate = recipe.estimatedPerServing {
            if matchedGrams > 0, totalGrams > 0 {
                // Fehlender Gewichtsanteil aus der Schätzung (Näherung: Nährwerte proportional zum Gewicht).
                let missingShare = 1 - matchedGrams / totalGrams
                basis = .mixed
                perServing = total.multiplied(by: 1 / servings) + estimate.multiplied(by: missingShare)
            } else {
                basis = .estimate
                perServing = estimate
            }
        } else {
            return nil
        }
        let portion = recipe.effectivePortionWeightG
        let per100g = portion > 0 ? perServing.multiplied(by: 100 / portion) : perServing
        return RecipeNutrition(perServing: perServing, per100g: per100g, basis: basis, unmatched: unmatched)
    }

    /// Nährwerte für eine Portion in Gramm (`nil` = eine Portion laut Rezept).
    public func forPortion(grams: Double?) -> Nutrients {
        guard let grams else { return perServing }
        return per100g.scaled(toGrams: grams)
    }
}

// MARK: - Tagesbilanz

/// Prüfung eines Plantags gegen das Tagesziel: geplantes Mittag + Abend + typisches Frühstück/Snacks.
/// Toleranz ±10 % bei kcal, Eiweiß mindestens 90 % des Ziels (Morton et al. 2018: ~1,6 g/kg/Tag).
public struct PlanDayCheck: Sendable, Equatable {
    public var day: Date
    public var planned: Nutrients
    public var otherMeals: Nutrients
    public var target: Nutrients
    /// Mahlzeiten ohne Nährwerte (Rezept fehlt oder nicht berechenbar).
    public var missingMeals: Int

    public static let kcalTolerance = 0.10

    public var total: Nutrients { planned + otherMeals }
    public var kcalDeviation: Double { target.kcal > 0 ? total.kcal / target.kcal - 1 : 0 }
    public var kcalWithinTolerance: Bool { abs(kcalDeviation) <= Self.kcalTolerance }
    public var proteinReached: Bool { total.proteinG >= target.proteinG * (1 - Self.kcalTolerance) }
    public var isOK: Bool { missingMeals == 0 && kcalWithinTolerance && proteinReached }

    public var summary: String {
        var parts = ["\(GermanFormat.integer(Int(total.kcal.rounded()))) von \(GermanFormat.integer(Int(target.kcal.rounded()))) kcal (\(GermanFormat.signedInteger(Int((kcalDeviation * 100).rounded()))) %)"]
        parts.append("Eiweiß \(Int(total.proteinG.rounded())) von \(Int(target.proteinG.rounded())) g")
        if missingMeals > 0 { parts.append("\(missingMeals) ohne Nährwerte") }
        return parts.joined(separator: " · ")
    }

    /// Prüft alle sieben Tage. `otherMeals` ist der typische Wert für Frühstück und Snacks.
    public static func check(plan: WeekPlan, recipes: [Recipe], target: Nutrients, otherMeals: Nutrients,
                             lookup: (RecipeIngredient) -> FoodItem?, calendar: Calendar = .germanWeek) -> [PlanDayCheck] {
        let byID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var cache: [UUID: RecipeNutrition?] = [:]
        func nutrition(_ recipe: Recipe) -> RecipeNutrition? {
            if let cached = cache[recipe.id] { return cached }
            let value = RecipeNutrition.calculate(recipe, lookup: lookup)
            cache[recipe.id] = value
            return value
        }
        return plan.days(calendar: calendar).map { day in
            var planned = Nutrients.zero
            var missing = 0
            for meal in plan.meals where calendar.isDate(meal.date, inSameDayAs: day) {
                if let recipe = byID[meal.recipeID], let values = nutrition(recipe) {
                    planned = planned + values.forPortion(grams: meal.myPortionG)
                } else {
                    missing += 1
                }
            }
            return PlanDayCheck(day: day, planned: planned, otherMeals: otherMeals, target: target, missingMeals: missing)
        }
    }
}
