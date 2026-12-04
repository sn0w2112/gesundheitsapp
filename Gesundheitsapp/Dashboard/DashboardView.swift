import SwiftUI
import SwiftData
import HealthCore

struct DashboardView: View {
    let viewModel: DashboardViewModel

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \HabitEntry.day) private var habits: [HabitEntry]

    private var noJuiceDays: Set<Date> {
        Set(habits.filter(\.noJuice).map(\.day))
    }

    private let columns = [GridItem(.adaptive(minimum: 250), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let message = viewModel.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(viewModel.tiles) { tile in
                            if tile.id == .noJuice {
                                TileView(tile: tile, actionTitle: tile.status == .good ? "Zurücknehmen" : "Abhaken", action: toggleNoJuice)
                            } else {
                                TileView(tile: tile)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Heute")
            .toolbar {
                ToolbarItem {
                    Button {
                        Task { await viewModel.refresh() }
                    } label: {
                        Label("Aktualisieren", systemImage: "arrow.clockwise")
                    }
                    .disabled(viewModel.isLoading)
                }
            }
        }
        .task {
            viewModel.update(noJuiceDays: noJuiceDays)
            await viewModel.refresh()
        }
        .onChange(of: noJuiceDays) { _, newValue in
            viewModel.update(noJuiceDays: newValue)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.title2.weight(.semibold))
            Spacer()
            Label("Quelle: \(viewModel.sourceName)", systemImage: "externaldrive")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func toggleNoJuice() {
        let today = viewModel.calendar.startOfDay(for: Date())
        if let entry = habits.first(where: { $0.day == today }) {
            entry.noJuice.toggle()
        } else {
            modelContext.insert(HabitEntry(day: today, noJuice: true))
        }
        try? modelContext.save()
    }
}

#Preview {
    DashboardView(viewModel: DashboardViewModel(source: TestDataSource()))
        .modelContainer(for: HabitEntry.self, inMemory: true)
        .frame(width: 1100, height: 780)
}
