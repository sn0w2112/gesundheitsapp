import SwiftUI
import SwiftData
import HealthCore

/// Hauptfenster mit den Bereichen „Heute“ (Dashboard), „Journal“, „Ernährung“, „Küche“ und „Ziele“.
/// Beim ersten Start fragt es die Ziele ab; die Zielwerte des Dashboards kommen danach aus den Zielen.
struct RootView: View {
    let dashboard: DashboardViewModel

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \GoalsRecord.updatedAt) private var goalRecords: [GoalsRecord]
    @State private var showsSetup = false

    private var record: GoalsRecord? { goalRecords.last }
    private var targets: Targets { record?.settings?.targets ?? .standard }

    var body: some View {
        TabView {
            DashboardView(viewModel: dashboard)
                .tabItem { Label("Heute", systemImage: "gauge.with.dots.needle.33percent") }
            JournalView(viewModel: dashboard)
                .tabItem { Label("Journal", systemImage: "square.and.pencil") }
            NutritionView(viewModel: dashboard, record: record)
                .tabItem { Label("Ernährung", systemImage: "fork.knife") }
            KitchenTab(viewModel: dashboard, record: record)
                .tabItem { Label("Küche", systemImage: "cart") }
            GoalsView(viewModel: dashboard, record: record)
                .tabItem { Label("Ziele", systemImage: "target") }
        }
        .onAppear {
            dashboard.update(targets: targets)
            dashboard.update(goals: record?.settings)
            showsSetup = record == nil
        }
        .onChange(of: targets) { _, newValue in
            dashboard.update(targets: newValue)
        }
        .onChange(of: record?.settings) { _, newValue in
            dashboard.update(goals: newValue)
        }
        .sheet(isPresented: $showsSetup) {
            GoalsEditor(
                purpose: .setup,
                settings: .initialSuggestion(today: Date()),
                currentWeightKg: dashboard.currentWeightAverage(),
                onSave: { settings in
                    modelContext.saveGoals(settings, existing: record)
                    showsSetup = false
                }
            )
            .interactiveDismissDisabled()
        }
    }
}
