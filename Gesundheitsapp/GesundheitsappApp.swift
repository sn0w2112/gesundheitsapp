import SwiftUI
import SwiftData
import HealthCore

@main
struct GesundheitsappApp: App {
    /// Datenquelle des Dashboards: Garmin, sobald ein API-Key im Schlüsselbund liegt, sonst Testdaten.
    /// Umschalten zur Laufzeit über „Garmin verbinden“ in der Symbolleiste.
    @State private var dashboard = DashboardViewModel(source: DataSourceFactory.makeCurrent())

    var body: some Scene {
        WindowGroup {
            RootView(dashboard: dashboard)
        }
        .modelContainer(for: [HabitEntry.self, JournalEntry.self, SessionRatingEntry.self, GoalsRecord.self, TrialCheckEntry.self, FoodLogEntry.self, FavoriteFood.self, RecipeRecord.self, WeekPlanRecord.self, KitchenProfileRecord.self])
        #if os(macOS)
        .defaultSize(width: 1100, height: 780)
        #endif
    }
}
