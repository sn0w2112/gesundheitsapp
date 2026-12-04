import SwiftUI
import HealthCore

/// Probier-Ziele als Wenn-dann-Pläne im Ziel-Formular.
struct TrialPlansSection: View {
    @Binding var plans: [TrialPlan]

    var body: some View {
        Section {
            ForEach($plans) { $plan in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Wenn").frame(width: 44, alignment: .leading).foregroundStyle(.secondary)
                        TextField("Situation", text: $plan.situation, prompt: Text("ich abends nach Hause komme"))
                    }
                    HStack {
                        Text("dann").frame(width: 44, alignment: .leading).foregroundStyle(.secondary)
                        TextField("Verhalten", text: $plan.action, prompt: Text("fülle ich als Erstes die Trinkflasche"))
                    }
                    HStack {
                        Stepper("Probezeit \(plan.trialWeeks) \(plan.trialWeeks == 1 ? "Woche" : "Wochen")", value: $plan.trialWeeks, in: 1...12)
                            .fixedSize()
                        Spacer()
                        Picker("Status", selection: $plan.status) {
                            Text("Läuft").tag(TrialPlan.Status.active)
                            Text("Behalten").tag(TrialPlan.Status.kept)
                            Text("Beendet").tag(TrialPlan.Status.ended)
                        }
                        .fixedSize()
                        Button(role: .destructive) {
                            plans.removeAll { $0.id == plan.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Plan löschen")
                    }
                }
                .padding(.vertical, 4)
            }
            Button {
                plans.append(TrialPlan(situation: "", action: "", startDate: Calendar.germanWeek.startOfDay(for: Date())))
            } label: {
                Label("Wenn-dann-Plan hinzufügen", systemImage: "plus")
            }
        } header: {
            Text("Probier-Ziele")
        } footer: {
            Text("Für neue Gewohnheiten: offen ausprobieren statt feste Vorgabe, als Wenn-dann-Plan formuliert. Nach der Probezeit entscheidest du: behalten, anpassen oder beenden. Quellen: \(TrialPlan.sources).")
        }
    }
}
