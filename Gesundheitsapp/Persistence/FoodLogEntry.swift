import Foundation
import SwiftData
import HealthCore

/// Ein Eintrag im Ernährungstagebuch, lokal in SwiftData. Nährwerte je 100 g als Kopie, damit spätere Änderungen
/// an Favoriten oder Rezepten vergangene Tage nicht verändern.
@Model
final class FoodLogEntry {
    var id: UUID
    /// Tagesbeginn (00:00 Uhr).
    var day: Date
    var mealRaw: String
    var name: String
    var grams: Double
    var kcalPer100: Double
    var proteinPer100: Double
    var carbsPer100: Double?
    var fatPer100: Double?
    var fiberPer100: Double?
    /// `FoodSource` als JSON.
    var sourceData: Data
    var createdAt: Date

    init(item: FoodLogItem, at now: Date = Date()) {
        id = item.id
        day = item.day
        mealRaw = item.meal.rawValue
        name = item.name
        grams = item.grams
        kcalPer100 = item.per100g.kcal
        proteinPer100 = item.per100g.proteinG
        carbsPer100 = item.per100g.carbsG
        fatPer100 = item.per100g.fatG
        fiberPer100 = item.per100g.fiberG
        sourceData = (try? JSONEncoder().encode(item.source)) ?? Data()
        createdAt = now
    }

    var item: FoodLogItem {
        FoodLogItem(
            id: id, day: day, meal: Meal(rawValue: mealRaw) ?? .snack, name: name, grams: grams,
            per100g: Nutrients(kcal: kcalPer100, proteinG: proteinPer100, carbsG: carbsPer100, fatG: fatPer100, fiberG: fiberPer100),
            source: (try? JSONDecoder().decode(FoodSource.self, from: sourceData)) ?? .manual
        )
    }
}

/// Favorit für Kleinkram (Frühstück, Snacks): Lebensmittel mit zuletzt gegessener Menge.
@Model
final class FavoriteFood {
    var id: UUID
    var name: String
    /// `FoodItem` als JSON.
    var payload: Data
    var lastGrams: Double
    var lastMealRaw: String
    var useCount: Int
    var lastUsed: Date

    init(food: FoodItem, grams: Double, meal: Meal, at now: Date = Date()) {
        id = food.id
        name = food.displayName
        payload = (try? JSONEncoder().encode(food)) ?? Data()
        lastGrams = grams
        lastMealRaw = meal.rawValue
        useCount = 0
        lastUsed = now
    }

    var food: FoodItem? { try? JSONDecoder().decode(FoodItem.self, from: payload) }
    var lastMeal: Meal { Meal(rawValue: lastMealRaw) ?? .snack }
}

extension ModelContext {
    /// Trägt ein Lebensmittel ein und aktualisiert den passenden Favoriten (falls vorhanden).
    func log(_ food: FoodItem, grams: Double, meal: Meal, day: Date, favorites: [FavoriteFood], makeFavorite: Bool) {
        insert(FoodLogEntry(item: FoodLogItem(food: food, grams: grams, day: day, meal: meal)))
        if let favorite = favorites.first(where: { $0.id == food.id }) {
            favorite.lastGrams = grams
            favorite.lastMealRaw = meal.rawValue
            favorite.useCount += 1
            favorite.lastUsed = Date()
        } else if makeFavorite {
            let favorite = FavoriteFood(food: food, grams: grams, meal: meal)
            favorite.useCount = 1
            insert(favorite)
        }
        try? save()
    }
}
