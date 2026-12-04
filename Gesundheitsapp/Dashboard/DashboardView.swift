import SwiftUI
import SwiftData
import HealthCore

struct DashboardView: View {
    let viewModel: DashboardViewModel

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \HabitEntry.day) private var habits: [HabitEntry]
    @Query(sort: \JournalEntry.day) private var journalEntries: [JournalEntry]
    @Query(sort: \SessionRatingEntry.start) private var ratingEntries: [SessionRatingEntry]
    @State private var showsGarminSettings = false

    private var noJuiceDays: Set<Date> {
        Set(habits.filter(\.noJuice).map(\.day))
    }

    private var journal: [JournalDay] { journalEntries.map(\.journalDay) }
    private var ratings: [SessionRating] { ratingEntries.map(\.rating) }

    private let columns = [GridItem(.adaptive(minimum: 250), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let message = viewModel.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                    if !viewModel.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(viewModel.notes, id: \.self) { note in
                                Label(note, systemImage: "info.circle")
                            }
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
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
                        showsGarminSettings = true
                    } label: {
                        Label("Garmin verbinden", systemImage: "applewatch.radiowaves.left.and.right")
                    }
                }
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
        .sheet(isPresented: $showsGarminSettings) {
            GarminSettingsView(viewModel: viewModel)
        }
        .task {
            viewModel.update(noJuiceDays: noJuiceDays, journal: journal, ratings: ratings)
            // Beim Tab-Wechsel nicht jedes Mal neu abrufen, nur beim ersten Erscheinen.
            if viewModel.lastUpdated == nil {
                await viewModel.refresh()
            }
        }
        .onChange(of: noJuiceDays) { _, newValue in
            viewModel.update(noJuiceDays: newValue)
        }
        .onChange(of: journal) { _, newValue in
            viewModel.update(journal: newValue)
        }
        .onChange(of: ratings) { _, newValue in
            viewModel.update(ratings: newValue)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.title2.weight(.semibold))
            Spacer()
            if let lastUpdated = viewModel.lastUpdated {
                Text("Stand \(lastUpdated.formatted(date: .omitted, time: .shortened))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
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
        .modelContainer(for: [HabitEntry.self, JournalEntry.self, SessionRatingEntry.self, GoalsRecord.self, TrialCheckEntry.self, FoodLogEntry.self, FavoriteFood.self], inMemory: true)
        .frame(width: 1100, height: 780)
}
