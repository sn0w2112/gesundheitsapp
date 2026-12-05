import SwiftUI
import HealthCore

/// Vorlieben-Formular. Fließt in die Texte für Claude und in die Portionen von Wochenplan und Einkaufsliste ein.
struct KitchenProfileForm: View {
    let onSave: (KitchenProfile) -> Void

    @State private var draft: KitchenProfile
    @State private var likes: String
    @State private var dislikes: String
    @State private var allergies: String
    @State private var saved = false

    init(profile: KitchenProfile, onSave: @escaping (KitchenProfile) -> Void) {
        self.onSave = onSave
        _draft = State(initialValue: profile)
        _likes = State(initialValue: profile.likes.joined(separator: ", "))
        _dislikes = State(initialValue: profile.dislikes.joined(separator: ", "))
        _allergies = State(initialValue: profile.allergies.joined(separator: ", "))
    }

    var body: some View {
        Form {
            Section("Haushalt") {
                Stepper("Erwachsene: \(draft.adults)", value: $draft.adults, in: 1...8)
                Stepper("Kinder: \(draft.children)", value: $draft.children, in: 0...8)
                if draft.children > 0 {
                    Stepper("Kinderportion: \(ShoppingList.formatAmount(draft.childPortionFactor))", value: $draft.childPortionFactor, in: 0.25...1, step: 0.25)
                }
                Text("Haushalt = \(ShoppingList.formatAmount(draft.householdPortions)) Portionen. Kinderportion ist ein Schätzwert, bitte an eure Mengen anpassen.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Standard je Mahlzeit (im Plan änderbar)") {
                Picker("Mittag", selection: $draft.lunchForHousehold) {
                    Text("Nur ich").tag(false)
                    Text("Haushalt").tag(true)
                }
                Picker("Abend", selection: $draft.dinnerForHousehold) {
                    Text("Nur ich").tag(false)
                    Text("Haushalt").tag(true)
                }
                Toggle("Mittags als Box zum Mitnehmen", isOn: $draft.lunchbox)
                Toggle("Keine Reste (Mengen genau planen)", isOn: $draft.noLeftovers)
            }
            Section("Kochen") {
                Stepper("Werktags höchstens \(draft.maxPrepMinutesWeekday) min", value: $draft.maxPrepMinutesWeekday, in: 10...120, step: 5)
                Stepper("Wochenende höchstens \(draft.maxPrepMinutesWeekend) min", value: $draft.maxPrepMinutesWeekend, in: 10...180, step: 5)
                Stepper("Fleischlose Tage pro Woche: \(draft.meatlessDaysPerWeek)", value: $draft.meatlessDaysPerWeek, in: 0...7)
                Stepper("Fisch pro Woche: \(draft.fishPerWeek)", value: $draft.fishPerWeek, in: 0...7)
            }
            Section("Geschmack (mit Komma trennen)") {
                TextField("Mag ich", text: $likes, axis: .vertical)
                TextField("Mag ich nicht", text: $dislikes, axis: .vertical)
                TextField("Allergien / Unverträglichkeiten", text: $allergies, axis: .vertical)
                TextField("Sonstige Hinweise", text: $draft.notes, axis: .vertical)
            }
            Section {
                LabeledContent("kcal") {
                    TextField("kcal", value: $draft.otherMealsStart.kcal, format: .number).frame(width: 80).multilineTextAlignment(.trailing)
                }
                LabeledContent("Eiweiß (g)") {
                    TextField("g", value: $draft.otherMealsStart.proteinG, format: .number).frame(width: 80).multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Frühstück + Snacks pro Tag (Startwert)")
            } footer: {
                Text("Gilt, bis dein Ernährungstagebuch \(KitchenProfile.minimumLoggedDays) Tage hat. Danach nimmt die App den Schnitt der letzten 14 Tage. Das Budget für Mittag + Abend ist Tagesziel minus diesem Wert.")
            }
            Section {
                HStack {
                    Button("Speichern") {
                        draft.likes = Self.split(likes)
                        draft.dislikes = Self.split(dislikes)
                        draft.allergies = Self.split(allergies)
                        onSave(draft)
                        saved = true
                    }
                    .keyboardShortcut("s")
                    if saved { Label("Gespeichert", systemImage: "checkmark").foregroundStyle(.green) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 760)
        .onChange(of: draft) { _, _ in saved = false }
    }

    static func split(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
