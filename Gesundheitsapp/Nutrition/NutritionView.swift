import SwiftUI
import SwiftData
import HealthCore

/// Reiter „Ernährung“: Tagesziel (kcal + Eiweiß), Einträge je Mahlzeit, Erfassen über Favoriten, BLS,
/// Open Food Facts oder eigene Angabe. Jede Eingabe wird sofort lokal gespeichert.
struct NutritionView: View {
    let viewModel: DashboardViewModel
    let record: GoalsRecord?

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodLogEntry.createdAt) private var entries: [FoodLogEntry]
    @Query(sort: \FavoriteFood.lastUsed, order: .reverse) private var favorites: [FavoriteFood]

    @State private var selectedDay = Calendar.germanWeek.startOfDay(for: Date())
    @State private var addingMeal: Meal?
    @State private var editingProfile = false
    @State private var showsCalculation = false

    private var calendar: Calendar { viewModel.calendar }
    private var today: Date { calendar.startOfDay(for: Date()) }
    private var goals: GoalSettings? { record?.settings }
    private var allItems: [FoodLogItem] { entries.map(\.item) }
    private var dayEntries: [FoodLogEntry] { entries.filter { calendar.isDate($0.day, inSameDayAs: selectedDay) } }
    private var target: NutritionTarget? { viewModel.nutritionTarget(goals: goals, items: allItems, on: selectedDay) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    dayHeader
                    summary
                    quickFavorites
                    ForEach(Meal.allCases, id: \.self) { meal in
                        mealSection(meal)
                    }
                    Text([BLSDatabase.attribution, OpenFoodFactsClient.attribution].joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
            }
            .navigationTitle("Ernährung")
            .toolbar {
                ToolbarItem {
                    Button {
                        editingProfile = true
                    } label: {
                        Label("Körperdaten", systemImage: "person.crop.circle")
                    }
                }
                ToolbarItem {
                    Button {
                        addingMeal = Meal.suggested(at: Date(), calendar: calendar)
                    } label: {
                        Label("Erfassen", systemImage: "plus")
                    }
                    .keyboardShortcut("n")
                }
            }
        }
        .sheet(item: $addingMeal) { meal in
            AddFoodSheet(meal: meal, day: selectedDay, favorites: favorites) { addingMeal = nil }
        }
        .sheet(isPresented: $editingProfile) {
            BodyProfileEditor(profile: goals?.nutrition ?? NutritionProfile()) { profile in
                var settings = goals ?? .initialSuggestion(today: Date())
                settings.nutrition = profile
                modelContext.saveGoals(settings, existing: record)
                editingProfile = false
            } onCancel: {
                editingProfile = false
            }
        }
        .task { viewModel.update(nutritionItems: allItems, goals: goals) }
        .onChange(of: entries.count) { _, _ in viewModel.update(nutritionItems: allItems, goals: goals) }
        .onChange(of: goals) { _, newValue in viewModel.update(goals: newValue) }
    }

    // MARK: Tag

    private var dayHeader: some View {
        HStack {
            Button { move(by: -1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Vortag")
            Text(selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.title2.weight(.semibold))
                .frame(minWidth: 240)
            Button { move(by: 1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Folgetag")
                .disabled(selectedDay >= today)
            if selectedDay != today {
                Button("Heute") { selectedDay = today }
            }
            Spacer()
        }
        .buttonStyle(.borderless)
    }

    private func move(by days: Int) {
        guard let day = calendar.date(byAdding: .day, value: days, to: selectedDay), day <= today else { return }
        selectedDay = day
    }

    // MARK: Tagesziel

    @ViewBuilder
    private var summary: some View {
        if let target {
            let result = NutritionEvaluation.evaluate(items: dayEntries.map(\.item), target: target, isComplete: selectedDay < today)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Tagesziel", systemImage: "target").font(.title3.weight(.semibold))
                    Spacer()
                    Button(showsCalculation ? "Rechnung ausblenden" : "Wie gerechnet?") { showsCalculation.toggle() }
                        .buttonStyle(.borderless)
                }
                meter(title: "Energie", value: result.intake.kcal, goal: target.kcal, unit: "kcal",
                      band: "Ziel ±10 %", status: result.kcalStatus)
                meter(title: "Eiweiß", value: result.intake.proteinG, goal: target.proteinG, unit: "g",
                      band: "mindestens 90 %", status: result.proteinStatus)
                if let carbs = result.intake.carbsG, let fat = result.intake.fatG {
                    Text("Kohlenhydrate \(Int(carbs.rounded())) g · Fett \(Int(fat.rounded())) g")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if showsCalculation {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(target.explanation, id: \.self) { Text("• " + $0) }
                        Text("Quellen: " + EnergyBalance.source + " · " + NutritionProfile.proteinSource + " · " + NutritionProfile.ActivityLevel.source)
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .textSelection(.enabled)
                }
            }
            .padding(16)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label("Körperdaten fehlen", systemImage: "person.crop.circle.badge.questionmark").font(.title3.weight(.semibold))
                Text("Für das Tagesziel braucht die App Geschlecht, Geburtsjahr, Größe und Alltagsaktivität. Das Gewicht kommt aus Garmin.")
                Button("Körperdaten eintragen") { editingProfile = true }
            }
            .padding(16)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func meter(title: String, value: Double, goal: Double, unit: String, band: String, status: TileStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("\(GermanFormat.integer(Int(value.rounded()))) / \(GermanFormat.integer(Int(goal.rounded()))) \(unit)")
                    .monospacedDigit()
                Image(systemName: status.symbol).foregroundStyle(status.color)
            }
            ProgressView(value: min(value / max(goal, 1), 1)).tint(status.color)
            Text(band).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Favoriten

    @ViewBuilder
    private var quickFavorites: some View {
        let top = favorites.sorted { $0.useCount > $1.useCount }.prefix(8)
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Favoriten – ein Klick trägt die letzte Menge ein").font(.headline)
                FlowLayout(spacing: 8) {
                    ForEach(Array(top)) { favorite in
                        Button {
                            guard let food = favorite.food else { return }
                            let meal = selectedDay == today ? Meal.suggested(at: Date(), calendar: calendar) : favorite.lastMeal
                            modelContext.log(food, grams: favorite.lastGrams, meal: meal, day: selectedDay, favorites: favorites, makeFavorite: false)
                        } label: {
                            Text("\(favorite.name) · \(GermanFormat.integer(Int(favorite.lastGrams.rounded()))) g")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    // MARK: Mahlzeiten

    private func mealSection(_ meal: Meal) -> some View {
        let mealEntries = dayEntries.filter { $0.mealRaw == meal.rawValue }
        let total = mealEntries.map(\.item).totalNutrients
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(meal.displayName).font(.title3.weight(.semibold))
                Spacer()
                if !mealEntries.isEmpty {
                    Text("\(GermanFormat.integer(Int(total.kcal.rounded()))) kcal · \(Int(total.proteinG.rounded())) g Eiweiß")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Button { addingMeal = meal } label: { Image(systemName: "plus.circle") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(meal.displayName) erfassen")
            }
            ForEach(mealEntries) { entry in
                let item = entry.item
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.name)
                        Text("\(GermanFormat.integer(Int(item.grams.rounded()))) g · \(item.source.displayName)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(GermanFormat.integer(Int(item.nutrients.kcal.rounded()))) kcal · \(GermanFormat.decimal(item.nutrients.proteinG)) g")
                        .monospacedDigit()
                    Button(role: .destructive) {
                        modelContext.delete(entry)
                        try? modelContext.save()
                    } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Eintrag löschen")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
    }
}

extension Meal: Identifiable {
    public var id: String { rawValue }
}

extension TileStatus {
    var symbol: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .mild, .caution: return "exclamationmark.circle.fill"
        case .alert: return "xmark.circle.fill"
        case .neutral: return "circle"
        }
    }
}

/// Einfacher Zeilenumbruch für Knöpfe.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
