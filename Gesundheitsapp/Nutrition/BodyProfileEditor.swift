import SwiftUI
import HealthCore

/// Körperdaten für den Grundumsatz (Mifflin-St Jeor) und das Eiweißziel.
struct BodyProfileEditor: View {
    @State var profile: NutritionProfile
    let onSave: (NutritionProfile) -> Void
    let onCancel: () -> Void

    private var problems: [String] { profile.problems(on: Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Körperdaten").font(.title2.weight(.semibold))
            Form {
                Picker("Geschlecht", selection: $profile.sex) {
                    ForEach(NutritionProfile.Sex.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                TextField("Geburtsjahr", value: $profile.birthYear, format: .number.grouping(.never))
                TextField("Größe (cm)", value: $profile.heightCm, format: .number)
                Picker("Alltag und Sport", selection: $profile.activity) {
                    ForEach(NutritionProfile.ActivityLevel.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Stepper("Eiweiß: \(GermanFormat.decimal(profile.proteinPerKg)) g je kg", value: $profile.proteinPerKg, in: 0.8...2.5, step: 0.1)
            }
            Text("Das Gewicht kommt aus Garmin (7-Tage-Schnitt). Der Aktivitätsfaktor ist nur der Startwert: Ab 14 vollständig erfassten Tagen schätzt die App deinen Verbrauch aus Essen und Gewichtsverlauf.")
                .font(.callout).foregroundStyle(.secondary)
            Text("Quellen: Mifflin et al. 1990 · \(NutritionProfile.ActivityLevel.source) · \(NutritionProfile.proteinSource)")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Abbrechen", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Speichern") { onSave(profile) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!problems.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 520)
    }
}
