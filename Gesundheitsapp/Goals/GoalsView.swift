import SwiftUI
import SwiftData
import HealthCore

/// Reiter „Ziele“: Übersicht der drei Ebenen und Probier-Ziele, Bearbeiten im Formular.
struct GoalsView: View {
    let viewModel: DashboardViewModel
    let record: GoalsRecord?

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TrialCheckEntry.day) private var trialChecks: [TrialCheckEntry]
    @State private var editing = false

    private var settings: GoalSettings { record?.settings ?? .initialSuggestion(today: Date()) }
    private var today: Date { Date() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    modeBanner
                    weightCard
                    habitsCard
                    extraCard
                    trialCard
                    if let record {
                        Text("Zuletzt geändert am \(record.updatedAt.formatted(date: .long, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
            }
            .navigationTitle("Ziele")
            .toolbar {
                ToolbarItem {
                    Button {
                        editing = true
                    } label: {
                        Label("Ziele bearbeiten", systemImage: "pencil")
                    }
                }
            }
        }
        .sheet(isPresented: $editing) {
            GoalsEditor(
                purpose: .edit, settings: settings, currentWeightKg: viewModel.currentWeightAverage(),
                onSave: { newSettings in
                    modelContext.saveGoals(newSettings, existing: record)
                    editing = false
                },
                onCancel: { editing = false }
            )
        }
    }

    // MARK: Karten

    private var modeBanner: some View {
        let mode = settings.mode(on: today)
        return Label(mode.description, systemImage: mode == .competition ? "flag.checkered" : "heart.fill")
            .font(.headline)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private var weightCard: some View {
        let w = settings.weight
        return GoalCard(title: "Gewichtsziel", symbol: "scalemass.fill") {
            Text("\(GermanFormat.decimal(w.startKg)) kg → \(GermanFormat.decimal(w.goalKg)) kg" + (w.targetDate.map { " bis \($0.formatted(date: .long, time: .omitted))" } ?? ""))
                .font(.title3.weight(.semibold))
            Text("Gestartet am \(w.startDate.formatted(date: .long, time: .omitted))")
                .foregroundStyle(.secondary)
            if let pace = GoalCheck.weightPace(w, currentKg: viewModel.currentWeightAverage(), today: today) {
                Label(pace.text, systemImage: pace.assessment.symbol)
                    .foregroundStyle(pace.assessment.color)
            }
            Text("Empfehlung 0,5–1 % KG pro Woche (\(WeightGoal.source)).")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var habitsCard: some View {
        let h = settings.habits
        return GoalCard(title: "Pflicht-Gewohnheiten", symbol: "checklist") {
            habitLine("Schlaf Ø 7 Tage", h.sleepHours.map { GermanFormat.hoursMinutes(seconds: Int($0 * 3600)) })
            habitLine("Schritte Ø pro Tag", h.dailySteps.map(GermanFormat.integer))
            habitLine("Rollentrainer pro Woche", h.trainerSessionsPerWeek.map { "\($0) Einheiten" })
            habitLine("Trinkmenge pro Tag", h.hydrationMl.map { GermanFormat.liters(milliliters: $0) })
            habitLine("Kein Saft", h.noJuice ? "täglich abhaken" : nil)
        }
    }

    private func habitLine(_ title: String, _ value: String?) -> some View {
        LabeledContent(title) {
            Text(value ?? "aus").foregroundStyle(value == nil ? .secondary : .primary)
        }
    }

    @ViewBuilder
    private var extraCard: some View {
        if let performance = settings.performance {
            GoalCard(title: "Leistungsziel", symbol: "bolt.fill") {
                Text(performance.displayTitle).font(.title3.weight(.semibold))
                Text([
                    performance.currentValue.map { "aktuell \(performance.format($0))" },
                    performance.targetValue.map { "Ziel \(performance.format($0))" },
                    performance.targetDate.map { "bis \($0.formatted(date: .long, time: .omitted))" }
                ].compactMap { $0 }.joined(separator: " · "))
                Text(performance.weeklyConsequence).foregroundStyle(.secondary)
            }
        } else if let event = settings.event {
            GoalCard(title: "Event", symbol: "flag.checkered") {
                Text(event.name).font(.title3.weight(.semibold))
                Text(event.date.formatted(date: .long, time: .omitted)).foregroundStyle(.secondary)
            }
        } else {
            GoalCard(title: "Leistung oder Event", symbol: "bolt") {
                Text("Kein Zusatzziel. Optional: ein Leistungsziel (z. B. FTP, 5-km-Zeit → eine gezielte Qualitätseinheit pro Woche) oder ein Event (→ Wettkampfmodus).")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var trialCard: some View {
        GoalCard(title: "Probier-Ziele", symbol: "lightbulb.fill") {
            let open = settings.trialPlans.filter { $0.status != .ended }
            if open.isEmpty {
                Text("Noch keine Wenn-dann-Pläne. Laufende Pläne hakst du abends im Journal ab. Neue Gewohnheiten erst einmal offen ausprobieren, z. B. „Wenn ich abends nach Hause komme, dann fülle ich die Trinkflasche.“")
                    .foregroundStyle(.secondary)
            }
            ForEach(open) { plan in
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.sentence)
                    Text(plan.adherence(trialChecks.map(\.check), on: today).text)
                        .font(.callout)
                    if plan.isReviewDue(on: today) {
                        HStack {
                            Label("Probezeit vorbei – wie war's?", systemImage: "clock.badge.questionmark")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Behalten") { setStatus(.kept, for: plan) }
                            Button("Beenden") { setStatus(.ended, for: plan) }
                            Button("Anpassen") { editing = true }
                        }
                    } else {
                        Text(plan.status == .kept
                             ? "Behalten – fester Teil der Routine"
                             : "Probezeit bis \(plan.reviewDate().formatted(date: .long, time: .omitted))")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func setStatus(_ status: TrialPlan.Status, for plan: TrialPlan) {
        var updated = settings
        guard let index = updated.trialPlans.firstIndex(where: { $0.id == plan.id }) else { return }
        updated.trialPlans[index].status = status
        modelContext.saveGoals(updated, existing: record)
    }
}

private struct GoalCard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
    }
}
