import SwiftUI
import SwiftData
import HealthCore

/// Erfassen: Lebensmittel suchen (Favoriten, BLS, Open Food Facts per Name oder Barcode) oder von der Packung
/// abtippen, dann Menge in Gramm und Mahlzeit wählen.
struct AddFoodSheet: View {
    let day: Date
    let favorites: [FavoriteFood]
    let onDone: () -> Void

    enum Source: String, CaseIterable, Identifiable {
        // Kurze Namen: macOS macht alle Segmente so breit wie das längste. Mit „Grundlebensmittel (BLS)“
        // war die Leiste breiter als das Fenster und hat es nach links aus dem Bild geschoben.
        case favorites = "Favoriten", bls = "Lebensmittel", openFoodFacts = "Markenprodukt", manual = "Eigene Angabe"
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var modelContext
    @State private var meal: Meal
    @State private var source: Source
    @State private var query = ""
    @State private var results: [FoodItem] = []
    @State private var isSearching = false
    @State private var message: String?
    @State private var selected: FoodItem?
    @State private var grams: Double = 100
    @State private var makeFavorite = true
    // Eigene Angabe
    @State private var manualName = ""
    @State private var manualKcal: Double = 0
    @State private var manualProtein: Double = 0

    init(meal: Meal, day: Date, favorites: [FavoriteFood], onDone: @escaping () -> Void) {
        self.day = day
        self.favorites = favorites
        self.onDone = onDone
        _meal = State(initialValue: meal)
        _source = State(initialValue: favorites.isEmpty ? .bls : .favorites)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Erfassen").font(.title2.weight(.semibold))
                Spacer()
                Picker("Mahlzeit", selection: $meal) {
                    ForEach(Meal.allCases) { Text($0.displayName).tag($0) }
                }
                .frame(width: 220)
            }
            Picker("Quelle", selection: $source) {
                ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .onChange(of: source) { _, _ in results = []; message = nil; selected = nil }

            if let selected {
                portionForm(selected)
            } else {
                switch source {
                case .favorites: favoritesList
                case .bls: searchList(prompt: "Grundlebensmittel (BLS), z. B. Haferflocken, Banane")
                case .openFoodFacts: searchList(prompt: "Produktname oder Barcode (EAN)")
                case .manual: manualForm
                }
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Schließen", action: onDone).keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        // Feste Größe: Mit nur minWidth nahm macOS die (kleinere) Idealbreite der Liste,
        // das Blatt wurde schmaler als der Inhalt und links/rechts abgeschnitten.
        .frame(width: 720, height: 600)
    }

    // MARK: Listen

    private var favoritesList: some View {
        List(favorites) { favorite in
            Button {
                if let food = favorite.food { choose(food, grams: favorite.lastGrams) }
            } label: {
                HStack {
                    Text(favorite.name)
                    Spacer()
                    Text("zuletzt \(GermanFormat.integer(Int(favorite.lastGrams.rounded()))) g").foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Favorit entfernen", role: .destructive) {
                    modelContext.delete(favorite)
                    try? modelContext.save()
                }
            }
        }
        .overlay {
            if favorites.isEmpty { Text("Noch keine Favoriten. Beim Erfassen „Als Favorit merken“ anhaken.").foregroundStyle(.secondary) }
        }
    }

    private func searchList(prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField(prompt, text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search() } }
                    .onChange(of: query) { _, _ in if source == .bls { Task { await search() } } }
                Button("Suchen") { Task { await search() } }
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || isSearching)
            }
            if isSearching { ProgressView().controlSize(.small) }
            if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
            List(results) { food in
                Button { choose(food, grams: food.defaultPortion?.grams ?? 100) } label: {
                    HStack {
                        Text(food.displayName)
                        Spacer()
                        Text("\(Int(food.per100g.kcal.rounded())) kcal · \(GermanFormat.decimal(food.per100g.proteinG)) g Eiweiß / 100 g")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .buttonStyle(.plain)
            }
            if source == .openFoodFacts {
                Text("Open Food Facts lebt von Nutzerangaben – Werte kurz mit der Packung vergleichen. Suche nur per „Suchen“ (Abruf-Limit der Datenbank).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var manualForm: some View {
        Form {
            TextField("Name", text: $manualName)
            TextField("kcal je 100 g", value: $manualKcal, format: .number)
            TextField("Eiweiß g je 100 g", value: $manualProtein, format: .number)
            Button("Weiter") {
                choose(FoodItem(name: manualName.trimmingCharacters(in: .whitespaces), source: .manual,
                                per100g: Nutrients(kcal: manualKcal, proteinG: manualProtein)), grams: 100)
            }
            .disabled(manualName.trimmingCharacters(in: .whitespaces).isEmpty || manualKcal <= 0 || manualProtein < 0)
        }
    }

    // MARK: Menge

    private func portionForm(_ food: FoodItem) -> some View {
        let nutrients = food.per100g.scaled(toGrams: grams)
        let isFavorite = favorites.contains { $0.id == food.id }
        return VStack(alignment: .leading, spacing: 12) {
            Text(food.displayName).font(.title3.weight(.semibold))
            Text("\(food.source.displayName) · \(Int(food.per100g.kcal.rounded())) kcal und \(GermanFormat.decimal(food.per100g.proteinG)) g Eiweiß je 100 g")
                .foregroundStyle(.secondary)
            HStack {
                TextField("Gramm", value: $grams, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                Text("g")
                if let portion = food.defaultPortion {
                    Button("\(portion.label) (\(GermanFormat.integer(Int(portion.grams.rounded()))) g)") { grams = portion.grams }
                }
            }
            Text("= \(GermanFormat.integer(Int(nutrients.kcal.rounded()))) kcal · \(GermanFormat.decimal(nutrients.proteinG)) g Eiweiß")
                .font(.headline).monospacedDigit()
            if !isFavorite { Toggle("Als Favorit merken", isOn: $makeFavorite) }
            HStack {
                Button("Zurück") { selected = nil }
                Spacer()
                Button("Eintragen") {
                    modelContext.log(food, grams: grams, meal: meal, day: day, favorites: favorites, makeFavorite: makeFavorite)
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(grams <= 0)
            }
        }
    }

    private func choose(_ food: FoodItem, grams: Double) {
        self.grams = grams
        selected = food
    }

    // MARK: Suche

    @MainActor
    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { results = []; return }
        message = nil
        switch source {
        case .bls:
            guard let bls = FoodCatalog.bls else {
                message = "Die BLS-Tabelle fehlt noch in der App."
                return
            }
            results = bls.search(text, limit: 50)
            if results.isEmpty { message = "Kein Treffer im BLS. Für Packungsware „Markenprodukt“ wählen." }
        case .openFoodFacts:
            isSearching = true
            defer { isSearching = false }
            do {
                if text.allSatisfy(\.isNumber), text.count >= 8 {
                    results = [try await FoodCatalog.openFoodFacts.product(barcode: text)]
                } else {
                    results = try await FoodCatalog.openFoodFacts.search(text)
                }
                if results.isEmpty { message = "Kein Produkt mit kcal- und Eiweißangabe gefunden." }
            } catch {
                results = []
                message = error.localizedDescription
            }
        case .favorites, .manual:
            break
        }
    }
}
