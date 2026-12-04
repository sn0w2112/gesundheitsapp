import SwiftUI
import SwiftData
import HealthCore
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Was die Küche aus der Ernährung (Schritt 6) braucht: Tagesziel, Frühstück/Snacks und Zuordnung von Zutaten.
struct KitchenNutrition {
    var dailyTarget: Nutrients?
    var otherMeals: Nutrients
    var lookup: (RecipeIngredient) -> FoodItem?
}

/// Reiter „Küche“: Wochenplan, Einkaufsliste, Rezepte und Vorlieben. Import aus dem Claude-Chat über die Symbolleiste.
struct KitchenView: View {
    let viewModel: DashboardViewModel
    let nutrition: KitchenNutrition

    enum Section: String, CaseIterable, Identifiable {
        case plan = "Wochenplan", shopping = "Einkaufsliste", recipes = "Rezepte", profile = "Vorlieben"
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RecipeRecord.title) private var recipeRecords: [RecipeRecord]
    @Query(sort: \WeekPlanRecord.startDate, order: .reverse) private var planRecords: [WeekPlanRecord]
    @Query(sort: \KitchenProfileRecord.updatedAt) private var profileRecords: [KitchenProfileRecord]

    @State private var section: Section = .plan
    @State private var importText: String?
    @State private var showsFileImporter = false
    @State private var copiedNotice: String?

    private var recipes: [Recipe] { recipeRecords.compactMap(\.recipe) }
    private var profile: KitchenProfile { profileRecords.last?.profile ?? .standard }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Bereich", selection: $section) {
                    ForEach(Section.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding([.horizontal, .top], 20)
                .frame(maxWidth: 760)

                switch section {
                case .plan:
                    WeekPlanView(planRecords: planRecords, recipes: recipes, profile: profile, nutrition: nutrition)
                case .shopping:
                    ShoppingListView(planRecord: planRecords.first, recipes: recipes, profile: profile)
                case .recipes:
                    RecipeListView(records: recipeRecords, nutrition: nutrition)
                case .profile:
                    KitchenProfileForm(profile: profile) { modelContext.saveKitchenProfile($0, existing: profileRecords.last) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .navigationTitle("Küche")
            .toolbar { toolbar }
            .overlay(alignment: .bottom) {
                if let copiedNotice {
                    Text(copiedNotice)
                        .padding(10)
                        .background(.regularMaterial, in: Capsule())
                        .padding()
                        .task {
                            try? await Task.sleep(for: .seconds(3))
                            self.copiedNotice = nil
                        }
                }
            }
        }
        .sheet(isPresented: Binding(get: { importText != nil }, set: { if !$0 { importText = nil } })) {
            ImportSheet(text: importText ?? "", recipeRecords: recipeRecords, planRecords: planRecords) { importText = nil }
        }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.json, .plainText]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            importText = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            Menu {
                Button("Wochenplan anfragen") { copy(weekPlanPrompt, notice: "Text für den Wochenplan kopiert – in den Claude-Chat einfügen.") }
                    .disabled(nutrition.dailyTarget == nil)
                Button("Rezept umwandeln (Bild/Link)") {
                    copy(ClaudePrompt.recipe(profile: profile, existing: recipes), notice: "Text kopiert – im Claude-Chat einfügen und Bild/Link anhängen.")
                }
            } label: {
                Label("Text für Claude", systemImage: "text.bubble")
            }
        }
        ToolbarItem {
            Menu {
                Button("Aus Zwischenablage") { importText = Clipboard.read() ?? "" }
                Button("Datei wählen …") { showsFileImporter = true }
            } label: {
                Label("Importieren", systemImage: "square.and.arrow.down")
            }
        }
    }

    private var weekPlanPrompt: String {
        ClaudePrompt.weekPlan(
            profile: profile, weekStart: nextMonday(), dailyTarget: nutrition.dailyTarget ?? .zero,
            otherMeals: nutrition.otherMeals, weightKg: viewModel.currentWeightAverage(), existing: recipes
        )
    }

    private func nextMonday() -> Date {
        let calendar = Calendar.germanWeek
        let today = calendar.startOfDay(for: Date())
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        return calendar.date(byAdding: .day, value: 7, to: weekStart) ?? today
    }

    private func copy(_ text: String, notice: String) {
        Clipboard.write(text)
        copiedNotice = notice
    }
}

enum Clipboard {
    static func read() -> String? {
        #if os(macOS)
        NSPasteboard.general.string(forType: .string)
        #else
        UIPasteboard.general.string
        #endif
    }

    static func write(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
