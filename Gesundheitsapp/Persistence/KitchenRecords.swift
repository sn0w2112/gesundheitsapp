import Foundation
import SwiftData
import HealthCore

/// Ein importiertes Rezept. Inhalt als JSON, damit neue Felder keine SwiftData-Migration brauchen.
@Model
final class RecipeRecord {
    @Attribute(.unique) var recipeId: UUID
    var key: String
    var title: String
    var payload: Data
    var updatedAt: Date

    init(recipe: Recipe, at now: Date = Date()) {
        recipeId = recipe.id
        key = recipe.key
        title = recipe.title
        payload = (try? JSONEncoder().encode(recipe)) ?? Data()
        updatedAt = now
    }

    var recipe: Recipe? { try? JSONDecoder().decode(Recipe.self, from: payload) }

    func store(_ recipe: Recipe, at now: Date = Date()) {
        guard let data = try? JSONEncoder().encode(recipe) else { return }
        key = recipe.key
        title = recipe.title
        payload = data
        updatedAt = now
    }
}

/// Ein Wochenplan mit abgehakten Einträgen der Einkaufsliste.
@Model
final class WeekPlanRecord {
    var startDate: Date
    var payload: Data
    var checkedItems: [String]
    var importedAt: Date

    init(plan: WeekPlan, at now: Date = Date()) {
        startDate = plan.startDate
        payload = (try? JSONEncoder().encode(plan)) ?? Data()
        checkedItems = []
        importedAt = now
    }

    var plan: WeekPlan? { try? JSONDecoder().decode(WeekPlan.self, from: payload) }

    func store(_ plan: WeekPlan) {
        guard let data = try? JSONEncoder().encode(plan) else { return }
        startDate = plan.startDate
        payload = data
    }
}

/// Das Küchenprofil (Vorlieben-Formular). Genau ein Datensatz.
@Model
final class KitchenProfileRecord {
    var payload: Data
    var updatedAt: Date

    init(profile: KitchenProfile, at now: Date = Date()) {
        payload = (try? JSONEncoder().encode(profile)) ?? Data()
        updatedAt = now
    }

    var profile: KitchenProfile? { try? JSONDecoder().decode(KitchenProfile.self, from: payload) }
}

extension ModelContext {
    /// Übernimmt einen geprüften Import: neue Rezepte anlegen, vorhandene (gleicher Kurzname) aktualisieren,
    /// Wochenplan für dieselbe Startwoche ersetzen.
    func apply(_ preview: RecipeImport.Preview, existing: [RecipeRecord], plans: [WeekPlanRecord]) {
        for recipe in preview.newRecipes { insert(RecipeRecord(recipe: recipe)) }
        for recipe in preview.updatedRecipes {
            if let record = existing.first(where: { $0.recipeId == recipe.id }) { record.store(recipe) }
            else { insert(RecipeRecord(recipe: recipe)) }
        }
        if let plan = preview.weekPlan {
            if let record = plans.first(where: { $0.startDate == plan.startDate }) {
                record.store(plan)
                record.checkedItems = []
            } else {
                insert(WeekPlanRecord(plan: plan))
            }
        }
        try? save()
    }

    func saveKitchenProfile(_ profile: KitchenProfile, existing: KitchenProfileRecord?) {
        if let existing {
            existing.payload = (try? JSONEncoder().encode(profile)) ?? existing.payload
            existing.updatedAt = Date()
        } else {
            insert(KitchenProfileRecord(profile: profile))
        }
        try? save()
    }
}
