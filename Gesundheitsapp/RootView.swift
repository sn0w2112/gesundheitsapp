import SwiftUI
import HealthCore

/// Hauptfenster mit den Bereichen „Heute“ (Dashboard) und „Journal“.
struct RootView: View {
    let dashboard: DashboardViewModel

    var body: some View {
        TabView {
            DashboardView(viewModel: dashboard)
                .tabItem { Label("Heute", systemImage: "gauge.with.dots.needle.33percent") }
            JournalView(viewModel: dashboard)
                .tabItem { Label("Journal", systemImage: "square.and.pencil") }
        }
    }
}
