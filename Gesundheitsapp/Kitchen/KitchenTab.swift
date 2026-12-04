import SwiftUI
import SwiftData
import HealthCore

/// Verbindet die Küche mit der Ernährung (Schritt 6): Tagesziel, Ø Frühstück/Snacks aus dem Tagebuch, BLS-Zuordnung.
struct KitchenTab: View {
    let viewModel: DashboardViewModel
    let record: GoalsRecord?

    @Query(sort: \FoodLogEntry.createdAt) private var entries: [FoodLogEntry]
    @Query(sort: \KitchenProfileRecord.updatedAt) private var profileRecords: [KitchenProfileRecord]

    var body: some View {
        KitchenView(viewModel: viewModel, nutrition: nutrition)
    }

    private var nutrition: KitchenNutrition {
        let items = entries.map(\.item)
        let today = Date()
        let target = viewModel.nutritionTarget(goals: record?.settings, items: items, on: today)
        let average = items.averagePerLoggedDay(meals: [.breakfast, .snack], before: today, calendar: viewModel.calendar)
        let profile = profileRecords.last?.profile ?? .standard
        let bls = FoodCatalog.bls
        return KitchenNutrition(
            dailyTarget: target.map { Nutrients(kcal: $0.kcal, proteinG: $0.proteinG) },
            otherMeals: profile.otherMeals(diaryAverage: average.average, loggedDays: average.loggedDays),
            lookup: { ingredient in bls?.resolve(name: ingredient.name, blsCode: ingredient.blsCode) }
        )
    }
}
