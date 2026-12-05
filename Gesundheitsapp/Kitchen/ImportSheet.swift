import SwiftUI
import SwiftData
import HealthCore

/// Prüft eine Importdatei aus dem Claude-Chat und zeigt vor dem Übernehmen, was sich ändert.
struct ImportSheet: View {
    let text: String
    let recipeRecords: [RecipeRecord]
    let planRecords: [WeekPlanRecord]
    let onClose: () -> Void

    @Environment(\.modelContext) private var modelContext

    private var result: Result<RecipeImport.Preview, RecipeImport.Failure> {
        do {
            return .success(try RecipeImport.parse(text, existing: recipeRecords.compactMap(\.recipe)))
        } catch let failure as RecipeImport.Failure {
            return .failure(failure)
        } catch {
            return .failure(RecipeImport.Failure(messages: [error.localizedDescription]))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch result {
                case .failure(let failure):
                    Section("Import nicht möglich") {
                        ForEach(failure.messages, id: \.self) { Label($0, systemImage: "xmark.octagon").foregroundStyle(.red) }
                    }
                    Section {
                        Text("Tipp: Die Fehlermeldungen in den Claude-Chat kopieren und um eine korrigierte Datei bitten.")
                            .foregroundStyle(.secondary)
                        Button("Fehler kopieren") { Clipboard.write(failure.description) }
                    }
                case .success(let preview):
                    if !preview.newRecipes.isEmpty {
                        Section("Neue Rezepte (\(preview.newRecipes.count))") {
                            ForEach(preview.newRecipes) { Text($0.title) }
                        }
                    }
                    if !preview.updatedRecipes.isEmpty {
                        Section("Aktualisierte Rezepte (\(preview.updatedRecipes.count))") {
                            ForEach(preview.updatedRecipes) { Text($0.title) }
                        }
                    }
                    if let plan = preview.weekPlan {
                        Section("Wochenplan") {
                            Text("Ab \(plan.startDate.formatted(date: .complete, time: .omitted)) mit \(plan.meals.count) Mahlzeiten")
                            if planRecords.contains(where: { $0.startDate == plan.startDate }) {
                                Label("Ersetzt den vorhandenen Plan dieser Woche (Häkchen der Einkaufsliste werden zurückgesetzt).", systemImage: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    if !preview.warnings.isEmpty {
                        Section("Hinweise") {
                            ForEach(preview.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Import prüfen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", action: onClose) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        if case .success(let preview) = result {
                            modelContext.apply(preview, existing: recipeRecords, plans: planRecords)
                        }
                        onClose()
                    }
                    .disabled({ if case .success = result { return false } else { return true } }())
                }
            }
        }
        .frame(minWidth: 560, idealWidth: 640, minHeight: 460, idealHeight: 540)
    }
}
