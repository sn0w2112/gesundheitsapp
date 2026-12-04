import SwiftUI
import SwiftData
import HealthCore

@main
struct GesundheitsappApp: App {
    /// Datenquelle des Dashboards. Für Schritt 2 wird hier die Garmin-Quelle eingesetzt.
    @State private var dashboard = DashboardViewModel(source: TestDataSource())

    var body: some Scene {
        WindowGroup {
            DashboardView(viewModel: dashboard)
        }
        .modelContainer(for: HabitEntry.self)
        #if os(macOS)
        .defaultSize(width: 1100, height: 780)
        #endif
    }
}
