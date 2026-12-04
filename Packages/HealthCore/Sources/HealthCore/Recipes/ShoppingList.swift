import Foundation

/// Einkaufsliste aus einem Wochenplan: Zutaten aller Mahlzeiten, hochgerechnet auf die geplanten Portionen,
/// gleiche Zutaten zusammengefasst und nach Abteilung sortiert. Vorrat (Salz, Öl …) steht separat.
public struct ShoppingList: Sendable, Equatable {
    public var sections: [Section]
    /// Vorratszutaten zum Prüfen (ohne Mengen-Summe in der Einkaufsliste).
    public var pantry: [Item]

    public struct Section: Sendable, Equatable, Identifiable {
        public var category: ShoppingCategory
        public var items: [Item]
        public var id: ShoppingCategory { category }
    }

    public struct Item: Sendable, Equatable, Identifiable {
        /// Stabiler Schlüssel (Name + Einheit), z. B. zum Abhaken.
        public var id: String
        public var name: String
        /// Summe in Gramm (bzw. ml).
        public var grams: Double
        /// Summe in Stück-Einheit, falls alle Vorkommen dieselbe Nicht-Gewichtseinheit haben (z. B. 3 „Stück“).
        public var count: Double?
        public var unit: String?
        /// Rezepte, die diese Zutat brauchen.
        public var recipes: [String]

        public var amountText: String {
            if let count, let unit {
                // Stückzahlen auf halbe Stück aufrunden.
                return "\(ShoppingList.formatAmount((count * 2).rounded(.up) / 2)) \(unit) (≈ \(ShoppingList.formatGrams(grams)))"
            }
            return ShoppingList.formatGrams(grams)
        }
    }

    public var isEmpty: Bool { sections.isEmpty && pantry.isEmpty }

    public static func build(plan: WeekPlan, recipes: [Recipe], profile: KitchenProfile) -> ShoppingList {
        let byID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var items: [String: (item: Item, category: ShoppingCategory, pantry: Bool, mixedUnits: Bool)] = [:]
        var order: [String] = []
        for meal in plan.meals {
            guard let recipe = byID[meal.recipeID] else { continue }
            let factor = meal.portions(profile: profile) / Double(max(recipe.servings, 1))
            for ingredient in recipe.ingredients where !ingredient.isOptional {
                let name = ingredient.name.trimmingCharacters(in: .whitespaces)
                let key = name.lowercased()
                let grams = ingredient.grams * factor
                let countUnit = ingredient.unit.flatMap { IngredientUnit.isWeight($0) ? nil : $0 }
                let count = countUnit.flatMap { _ in ingredient.amount.map { $0 * factor } }
                if var existing = items[key] {
                    existing.item.grams += grams
                    if !existing.item.recipes.contains(recipe.title) { existing.item.recipes.append(recipe.title) }
                    if existing.item.unit == countUnit, let count, let old = existing.item.count {
                        existing.item.count = old + count
                    } else if existing.item.count != nil || count != nil {
                        existing.mixedUnits = true
                    }
                    existing.pantry = existing.pantry && ingredient.isPantry
                    items[key] = existing
                } else {
                    order.append(key)
                    let item = Item(id: key, name: name, grams: grams, count: count, unit: count == nil ? nil : countUnit, recipes: [recipe.title])
                    items[key] = (item, ingredient.category, ingredient.isPantry, false)
                }
            }
        }
        var sections: [ShoppingCategory: [Item]] = [:]
        var pantry: [Item] = []
        for key in order {
            guard let entry = items[key] else { continue }
            var item = entry.item
            if entry.mixedUnits { item.count = nil; item.unit = nil }
            if entry.pantry { pantry.append(item) } else { sections[entry.category, default: []].append(item) }
        }
        let sorted = ShoppingCategory.allCases.compactMap { category in
            sections[category].map { Section(category: category, items: $0.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }) }
        }
        return ShoppingList(sections: sorted, pantry: pantry.sorted { $0.name.localizedCompare($1.name) == .orderedAscending })
    }

    /// Text zum Teilen (z. B. in Erinnerungen oder per Nachricht).
    public func plainText(checked: Set<String> = []) -> String {
        var lines: [String] = []
        for section in sections {
            let open = section.items.filter { !checked.contains($0.id) }
            guard !open.isEmpty else { continue }
            lines.append(section.category.displayName)
            lines.append(contentsOf: open.map { "- \($0.name): \($0.amountText)" })
            lines.append("")
        }
        if !pantry.isEmpty {
            lines.append("Vorrat prüfen")
            lines.append(contentsOf: pantry.map { "- \($0.name)" })
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Gramm auf sinnvolle Einkaufsgrößen gerundet: unter 100 g auf 5 g, darüber auf 10 g, ab 1 kg als „1,2 kg“.
    static func formatGrams(_ grams: Double) -> String {
        if grams >= 1000 { return GermanFormat.decimal(grams / 1000) + " kg" }
        let step = grams < 100 ? 5.0 : 10.0
        let rounded = max(step, (grams / step).rounded(.up) * step)
        return GermanFormat.decimal(rounded, fractionDigits: 0) + " g"
    }

    /// Mengen ohne unnötige Nachkommastellen: „2“, „1,5“.
    public static func formatAmount(_ value: Double) -> String {
        value.rounded() == value ? GermanFormat.decimal(value, fractionDigits: 0) : GermanFormat.decimal(value, fractionDigits: 1)
    }
}
