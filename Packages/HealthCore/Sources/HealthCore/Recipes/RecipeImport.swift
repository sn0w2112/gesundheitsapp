import Foundation

/// Liest Importdateien, die Claude im Chat erzeugt (Format „gesundheitsapp-import“, Version 1).
/// Beschreibung des Formats: Docs/Rezeptimport.md und Docs/import-schema-v1.json.
public enum RecipeImport {
    public static let format = "gesundheitsapp-import"
    public static let version = 1

    /// Ergebnis vor dem Übernehmen: neue und geänderte Rezepte, optional ein Wochenplan, Hinweise.
    public struct Preview: Sendable, Equatable {
        public var newRecipes: [Recipe]
        /// Rezepte mit bereits vorhandenem Kurznamen. Sie behalten ihre ID, damit Tagebuch-Einträge gültig bleiben.
        public var updatedRecipes: [Recipe]
        public var weekPlan: WeekPlan?
        public var warnings: [String]

        public var allRecipes: [Recipe] { newRecipes + updatedRecipes }
    }

    public struct Failure: Error, Sendable, Equatable, CustomStringConvertible {
        public var messages: [String]
        public init(messages: [String]) { self.messages = messages }
        public var description: String { messages.joined(separator: "\n") }
    }

    /// Prüft den Text (Datei oder Zwischenablage). Akzeptiert auch Text mit Erklärungen oder ```json-Zäunen
    /// drumherum: verwendet wird alles von der ersten „{“ bis zur letzten „}“.
    public static func parse(_ text: String, existing: [Recipe], now: Date = Date(), calendar: Calendar = .germanWeek) throws -> Preview {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw Failure(messages: ["Kein JSON gefunden. Die Importdatei muss mit „{“ beginnen und mit „}“ enden."])
        }
        let json = Data(text[start...end].utf8)
        let file: FileDTO
        do {
            file = try JSONDecoder().decode(FileDTO.self, from: json)
        } catch let error as DecodingError {
            throw Failure(messages: ["JSON passt nicht zum Format: \(describe(error))"])
        } catch {
            throw Failure(messages: ["JSON nicht lesbar: \(error.localizedDescription)"])
        }

        var errors: [String] = []
        var warnings: [String] = []
        if file.format != format { errors.append("„format“ muss „\(format)“ sein, ist aber „\(file.format)“.") }
        if file.version != version { errors.append("Version \(file.version) wird nicht unterstützt (erwartet \(version)).") }
        if (file.recipes ?? []).isEmpty && file.weekPlan == nil {
            errors.append("Die Datei enthält weder Rezepte noch einen Wochenplan.")
        }

        // Rezepte
        let existingByKey = Dictionary(existing.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var seenKeys: Set<String> = []
        var newRecipes: [Recipe] = []
        var updatedRecipes: [Recipe] = []
        for (index, dto) in (file.recipes ?? []).enumerated() {
            let label = dto.title.isEmpty ? "Rezept \(index + 1)" : "„\(dto.title)“"
            let key = slug(dto.key ?? dto.title)
            if key.isEmpty { errors.append("\(label): Titel fehlt."); continue }
            if !seenKeys.insert(key).inserted { errors.append("\(label): Kurzname „\(key)“ kommt doppelt vor."); continue }
            switch makeRecipe(dto, key: key, label: label, now: now) {
            case .failure(let failure):
                errors.append(contentsOf: failure.messages)
            case .success(let (recipe, recipeWarnings)):
                warnings.append(contentsOf: recipeWarnings)
                if let old = existingByKey[key] {
                    var updated = recipe
                    updated.id = old.id
                    updatedRecipes.append(updated)
                } else {
                    newRecipes.append(recipe)
                }
            }
        }

        // Wochenplan
        var plan: WeekPlan?
        if let planDTO = file.weekPlan {
            var lookup = existingByKey.mapValues(\.id)
            for recipe in newRecipes + updatedRecipes { lookup[recipe.key] = recipe.id }
            switch makePlan(planDTO, recipeIDs: lookup, calendar: calendar) {
            case .failure(let failure): errors.append(contentsOf: failure.messages)
            case .success(let (weekPlan, planWarnings)):
                plan = weekPlan
                warnings.append(contentsOf: planWarnings)
            }
        }

        if !errors.isEmpty { throw Failure(messages: errors) }
        return Preview(newRecipes: newRecipes, updatedRecipes: updatedRecipes, weekPlan: plan, warnings: warnings)
    }

    // MARK: Rezept

    private static func makeRecipe(_ dto: RecipeDTO, key: String, label: String, now: Date) -> Result<(Recipe, [String]), Failure> {
        var errors: [String] = []
        var warnings: [String] = []
        if dto.servings < 1 { errors.append("\(label): „servings“ muss mindestens 1 sein.") }
        if dto.ingredients.isEmpty { errors.append("\(label): Zutatenliste ist leer.") }
        if let weight = dto.portionWeightG, weight <= 0 { errors.append("\(label): „portionWeightG“ muss größer als 0 sein.") }

        var ingredients: [RecipeIngredient] = []
        for item in dto.ingredients {
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { errors.append("\(label): Zutat ohne Namen."); continue }
            guard let grams = item.grams ?? gramsFromAmount(item.amount, unit: item.unit), grams > 0 else {
                errors.append("\(label): Zutat „\(name)“ braucht „grams“ (> 0)."); continue
            }
            var category = ShoppingCategory.other
            if let raw = item.category {
                if let parsed = ShoppingCategory(rawValue: raw) { category = parsed }
                else { warnings.append("\(label): Kategorie „\(raw)“ bei „\(name)“ unbekannt, „Sonstiges“ verwendet.") }
            }
            ingredients.append(RecipeIngredient(
                name: name, amount: item.amount, unit: item.unit?.trimmingCharacters(in: .whitespaces), grams: grams,
                blsCode: item.blsCode, category: category, isOptional: item.optional ?? false, isPantry: item.pantry ?? false
            ))
        }

        var meals: Set<MealSlot> = []
        for raw in dto.meals ?? ["lunch", "dinner"] {
            if let slot = MealSlot(rawValue: raw) { meals.insert(slot) }
            else { warnings.append("\(label): Mahlzeit „\(raw)“ unbekannt (erlaubt: lunch, dinner).") }
        }
        if meals.isEmpty { meals = [.lunch, .dinner] }

        var estimate: Nutrients?
        if let n = dto.perServing {
            if n.kcal < 0 || n.proteinG < 0 { warnings.append("\(label): negative Nährwerte ignoriert.") }
            else { estimate = Nutrients(kcal: n.kcal, proteinG: n.proteinG, carbsG: n.carbsG, fatG: n.fatG, fiberG: n.fiberG) }
        }

        if !errors.isEmpty { return .failure(Failure(messages: errors)) }
        let recipe = Recipe(
            key: key, title: dto.title.trimmingCharacters(in: .whitespacesAndNewlines), servings: dto.servings,
            portionWeightG: dto.portionWeightG, meals: meals, prepMinutes: dto.prepMinutes, tags: dto.tags ?? [],
            ingredients: ingredients, steps: dto.steps ?? [], sourceURL: dto.sourceUrl, notes: dto.notes,
            estimatedPerServing: estimate, importedAt: now
        )
        return .success((recipe, warnings))
    }

    static func gramsFromAmount(_ amount: Double?, unit: String?) -> Double? {
        guard let amount, let unit else { return nil }
        switch unit.lowercased().trimmingCharacters(in: .whitespaces) {
        case "g", "gramm", "ml": return amount
        case "kg", "l": return amount * 1000
        default: return nil
        }
    }

    // MARK: Wochenplan

    private static func makePlan(_ dto: WeekPlanDTO, recipeIDs: [String: UUID], calendar: Calendar) -> Result<(WeekPlan, [String]), Failure> {
        var errors: [String] = []
        var warnings: [String] = []
        guard let start = parseDate(dto.startDate, calendar: calendar) else {
            return .failure(Failure(messages: ["Wochenplan: „startDate“ „\(dto.startDate)“ ist kein Datum im Format JJJJ-MM-TT."]))
        }
        let end = calendar.date(byAdding: .day, value: 7, to: start)!
        var meals: [PlannedMeal] = []
        for (index, item) in dto.meals.enumerated() {
            let label = "Wochenplan, Eintrag \(index + 1)"
            guard let date = parseDate(item.date, calendar: calendar) else {
                errors.append("\(label): Datum „\(item.date)“ ungültig."); continue
            }
            guard let slot = MealSlot(rawValue: item.slot) else {
                errors.append("\(label): „slot“ muss lunch oder dinner sein."); continue
            }
            let key = slug(item.recipe)
            guard let recipeID = recipeIDs[key] else {
                errors.append("\(label): Rezept „\(item.recipe)“ ist weder in der Datei noch in der App."); continue
            }
            if let portions = item.portions, portions <= 0 { errors.append("\(label): „portions“ muss größer als 0 sein."); continue }
            if date < start || date >= end { warnings.append("\(label): \(item.date) liegt außerhalb der Planwoche.") }
            if let old = meals.firstIndex(where: { $0.date == date && $0.slot == slot }) {
                warnings.append("\(label): \(item.date) \(slot.displayName) doppelt, der spätere Eintrag gilt.")
                meals.remove(at: old)
            }
            meals.append(PlannedMeal(date: date, slot: slot, recipeID: recipeID, portions: item.portions,
                                     myPortionG: item.myPortionG, note: item.note))
        }
        if dto.meals.isEmpty { warnings.append("Wochenplan enthält keine Mahlzeiten.") }
        if !errors.isEmpty { return .failure(Failure(messages: errors)) }
        return .success((WeekPlan(startDate: start, meals: meals.sorted()), warnings))
    }

    static func parseDate(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        components.calendar = calendar
        guard components.isValidDate, let date = calendar.date(from: components) else { return nil }
        return calendar.startOfDay(for: date)
    }

    /// Kurzname: klein, Umlaute ersetzt, nur a–z, 0–9 und Bindestriche.
    public static func slug(_ text: String) -> String {
        let replaced = text.lowercased()
            .replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ß", with: "ss")
        var result = ""
        for scalar in replaced.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) { result.unicodeScalars.append(scalar) }
            else if !result.hasSuffix("-") && !result.isEmpty { result.append("-") }
        }
        while result.hasSuffix("-") { result.removeLast() }
        return result
    }

    private static func describe(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context) -> String {
            let joined = context.codingPath.map { key in key.intValue.map { "[\($0)]" } ?? key.stringValue }.joined(separator: ".")
            return joined.isEmpty ? "oberste Ebene" : joined
        }
        switch error {
        case .keyNotFound(let key, let context): return "Feld „\(key.stringValue)“ fehlt (\(path(context)))."
        case .typeMismatch(_, let context): return "falscher Typ bei \(path(context))."
        case .valueNotFound(_, let context): return "Wert fehlt bei \(path(context))."
        case .dataCorrupted(let context): return "ungültige Daten bei \(path(context))."
        @unknown default: return "unbekannter Fehler."
        }
    }

    // MARK: Dateiformat

    struct FileDTO: Decodable {
        var format: String
        var version: Int
        var recipes: [RecipeDTO]?
        var weekPlan: WeekPlanDTO?
    }

    struct RecipeDTO: Decodable {
        var key: String?
        var title: String
        var servings: Int
        var portionWeightG: Double?
        var meals: [String]?
        var prepMinutes: Int?
        var tags: [String]?
        var ingredients: [IngredientDTO]
        var steps: [String]?
        var sourceUrl: String?
        var notes: String?
        var perServing: NutritionDTO?
    }

    struct IngredientDTO: Decodable {
        var name: String
        var amount: Double?
        var unit: String?
        var grams: Double?
        var blsCode: String?
        var category: String?
        var optional: Bool?
        var pantry: Bool?
    }

    struct NutritionDTO: Decodable {
        var kcal: Double
        var proteinG: Double
        var carbsG: Double?
        var fatG: Double?
        var fiberG: Double?
    }

    struct WeekPlanDTO: Decodable {
        var startDate: String
        var meals: [PlannedMealDTO]
    }

    struct PlannedMealDTO: Decodable {
        var date: String
        var slot: String
        var recipe: String
        var portions: Double?
        var myPortionG: Double?
        var note: String?
    }
}
