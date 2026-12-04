import SwiftUI
import SwiftData
import HealthCore

/// Alle importierten Rezepte mit Zutaten, Zubereitung und Nährwerten je Portion.
struct RecipeListView: View {
    let records: [RecipeRecord]
    let nutrition: KitchenNutrition

    @Environment(\.modelContext) private var modelContext
    @State private var selection: UUID?

    var body: some View {
        if records.isEmpty {
            ContentUnavailableView("Noch keine Rezepte", systemImage: "book",
                                   description: Text("„Text für Claude → Rezept umwandeln“ kopieren, im Chat Bild oder Link anhängen, Antwort importieren."))
        } else {
            HStack(spacing: 0) {
                List(records, id: \.recipeId, selection: $selection) { record in
                    VStack(alignment: .leading) {
                        Text(record.title)
                        Text(record.key).font(.caption).foregroundStyle(.secondary)
                    }
                    .contextMenu {
                        Button("Löschen", role: .destructive) {
                            modelContext.delete(record)
                            try? modelContext.save()
                        }
                    }
                }
                .frame(width: 260)
                Divider()
                if let recipe = records.first(where: { $0.recipeId == selection })?.recipe {
                    RecipeDetail(recipe: recipe, nutrition: RecipeNutrition.calculate(recipe, lookup: nutrition.lookup))
                } else {
                    Text("Rezept auswählen").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

struct RecipeDetail: View {
    let recipe: Recipe
    let nutrition: RecipeNutrition?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(recipe.title).font(.title2.weight(.semibold))
                Text(facts).foregroundStyle(.secondary)
                if let nutrition {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Je Portion (\(Int(recipe.effectivePortionWeightG.rounded())) g): \(Int(nutrition.perServing.kcal.rounded())) kcal · \(Int(nutrition.perServing.proteinG.rounded())) g Eiweiß")
                            .font(.headline)
                        Text("Je 100 g: \(Int(nutrition.per100g.kcal.rounded())) kcal · \(GermanFormat.decimal(nutrition.per100g.proteinG)) g Eiweiß – \(nutrition.basis.displayName)")
                            .font(.caption)
                        if !nutrition.unmatched.isEmpty {
                            Text("Ohne Datenbank-Treffer: \(nutrition.unmatched.joined(separator: ", "))")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                } else {
                    Text("Keine Nährwerte: Zutaten nicht in der Datenbank und keine Schätzung im Import.").foregroundStyle(.orange)
                }
                Text("Zutaten für \(recipe.servings) Portionen").font(.headline)
                ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, item in
                    Text("• " + item.displayText + (item.isOptional ? " (optional)" : ""))
                }
                if !recipe.steps.isEmpty {
                    Text("Zubereitung").font(.headline)
                    ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                        Text("\(index + 1). \(step)")
                    }
                }
                if let notes = recipe.notes { Text(notes).foregroundStyle(.secondary) }
                if let url = recipe.sourceURL.flatMap(URL.init(string:)) { Link("Quelle öffnen", destination: url) }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
    }

    private var facts: String {
        var parts = [recipe.meals.sorted().map(\.displayName).joined(separator: " / ")]
        if let minutes = recipe.prepMinutes { parts.append("\(minutes) min") }
        parts.append(contentsOf: recipe.tags)
        return parts.joined(separator: " · ")
    }
}
