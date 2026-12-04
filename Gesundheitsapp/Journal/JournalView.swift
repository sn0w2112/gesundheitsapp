import SwiftUI
import SwiftData
import HealthCore

/// Journal: morgens Hooper-Index, abends Krankheit (Neck-Check) und Alkohol, nach jeder Einheit Session-RPE.
/// Jede Eingabe wird sofort lokal gespeichert.
struct JournalView: View {
    let viewModel: DashboardViewModel

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \JournalEntry.day) private var entries: [JournalEntry]
    @Query(sort: \SessionRatingEntry.start) private var ratingEntries: [SessionRatingEntry]
    @Query(sort: \GoalsRecord.updatedAt) private var goalRecords: [GoalsRecord]
    @Query(sort: \TrialCheckEntry.day) private var trialChecks: [TrialCheckEntry]

    @AppStorage("journal.optional.lateMeal") private var showsLateMeal = false
    @AppStorage("journal.optional.caffeineAfter14") private var showsCaffeine = false
    @AppStorage("journal.optional.screenInBed") private var showsScreen = false

    @State private var selectedDay = Calendar.germanWeek.startOfDay(for: Date())
    @State private var showsSettings = false

    private var calendar: Calendar { viewModel.calendar }
    private var today: Date { calendar.startOfDay(for: Date()) }
    private var entry: JournalEntry? { entries.first { $0.day == selectedDay } }
    private var ratings: [SessionRating] { ratingEntries.map(\.rating) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    dayHeader
                    morningSection
                    eveningSection
                    sessionsSection
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
            }
            .navigationTitle("Journal")
            .toolbar {
                ToolbarItem {
                    Button {
                        showsSettings = true
                    } label: {
                        Label("Fragen auswählen", systemImage: "slider.horizontal.3")
                    }
                    .popover(isPresented: $showsSettings) { optionalSettings }
                }
            }
        }
    }

    // MARK: Tag

    private var dayHeader: some View {
        HStack {
            Button {
                move(by: -1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Vortag")
            Text(selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.title2.weight(.semibold))
                .frame(minWidth: 240)
            Button {
                move(by: 1)
            } label: {
                Image(systemName: "chevron.right")
            }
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

    // MARK: Morgen

    private var morningSection: some View {
        JournalSection(
            title: "Morgen: Wie geht es dir?",
            symbol: "sunrise",
            done: entry?.hooper != nil,
            footnote: "Hooper-Index (Hooper & Mackinnon 1995). 1 = sehr gut, 7 = sehr schlecht. Direkt nach dem Aufstehen ausfüllen."
        ) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                ForEach(HooperScores.Item.allCases, id: \.self) { item in
                    GridRow {
                        Text(item.displayName).font(.headline)
                        VStack(alignment: .leading, spacing: 2) {
                            ScaleButtons(
                                values: HooperScores.range,
                                selected: entry?.hooperValue(item),
                                tint: { Color.burden($0, alertFrom: HooperScores.itemAlertThreshold, cautionFrom: 5) }
                            ) { value in
                                editEntry { $0.setHooperValue(value, for: item) }
                            }
                            HStack {
                                Text(item.anchors.low)
                                Spacer()
                                Text(item.anchors.high)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: 380)
                    }
                }
            }
            if let assessment = JournalEvaluation.assessHooper(entries.map(\.journalDay), on: selectedDay, calendar: calendar) {
                hooperSummary(assessment)
            }
        }
    }

    private func hooperSummary(_ assessment: HooperAssessment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: assessment.isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(assessment.isWarning ? .orange : .green)
                Text("Hooper-Index \(assessment.total) von 28").font(.headline)
            }
            if let baseline = assessment.baseline {
                Text("Dein Schnitt der letzten 4 Wochen: \(baseline.mean.formatted(.number.precision(.fractionLength(1)))) – auffällig ab \(baseline.alertThreshold.formatted(.number.precision(.fractionLength(1)))) (Mittel + 1 SD).")
            } else {
                Text("Eigener Vergleichswert ab \(JournalEvaluation.baselineMinimumEntries) Morgen-Checks.")
            }
            if !assessment.alertItems.isEmpty {
                Text("Auffällig (≥ 6): \(assessment.alertItems.map(\.displayName).joined(separator: ", ")).")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    // MARK: Abend

    private var enabledOptionalItems: [OptionalJournalItem] {
        OptionalJournalItem.allCases.filter { item in
            switch item {
            case .lateMeal: return showsLateMeal
            case .caffeineAfter14: return showsCaffeine
            case .screenInBed: return showsScreen
            }
        }
    }

    private var eveningSection: some View {
        JournalSection(
            title: "Abend: Wie war der Tag?",
            symbol: "moon.stars",
            done: entry.map { $0.journalDay.hasEveningCheck } ?? false,
            footnote: "Neck-Check (Eichner 1993): Beschwerden nur über dem Hals → locker möglich; unter dem Hals oder Fieber → Pause."
        ) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Krankheitszeichen").font(.headline)
                HStack(spacing: 6) {
                    ForEach(IllnessCheck.allCases, id: \.self) { check in
                        Button(check.displayName) {
                            editEntry { $0.illness = check; $0.eveningLoggedAt = Date() }
                        }
                        .buttonStyle(.bordered)
                        .tint(entry?.illness == check ? illnessColor(check) : .secondary)
                        .fontWeight(entry?.illness == check ? .bold : .regular)
                        .help(check.explanation)
                    }
                }
                if let illness = entry?.illness {
                    Label(illness.advice, systemImage: illness.blocksTraining ? "cross.case.fill" : "figure.walk")
                        .font(.callout)
                        .foregroundStyle(illnessColor(illness))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Alkohol (Standardgetränke)").font(.headline)
                ScaleButtons(
                    values: 0...8,
                    selected: entry?.alcoholDrinks,
                    tint: { Color.burden($0, alertFrom: 3, cautionFrom: 1) }
                ) { value in
                    editEntry { $0.alcoholDrinks = value; $0.eveningLoggedAt = Date() }
                }
                Text("1 Getränk ≈ 0,33 l Bier, 0,1–0,15 l Wein oder 4 cl Schnaps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(enabledOptionalItems, id: \.self) { item in
                HStack {
                    Text(item.displayName).font(.headline)
                    Spacer()
                    YesNoButtons(selected: entry?.optionalAnswer(item)) { value in
                        editEntry { $0.setOptionalAnswer(value, for: item) }
                    }
                }
            }

            if !trialPlansOfDay.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Probier-Ziele: heute umgesetzt?").font(.headline)
                    ForEach(trialPlansOfDay) { plan in
                        HStack(alignment: .firstTextBaseline) {
                            Text(plan.sentence)
                            Spacer()
                            YesNoButtons(selected: trialCheck(plan)?.done) { value in
                                setTrialCheck(plan, done: value)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Probier-Ziele

    private var trialPlansOfDay: [TrialPlan] {
        (goalRecords.last?.settings?.trialPlans ?? []).filter { $0.asksInJournal(on: selectedDay, calendar: calendar) }
    }

    private func trialCheck(_ plan: TrialPlan) -> TrialCheckEntry? {
        trialChecks.first { $0.planId == plan.id && $0.day == selectedDay }
    }

    private func setTrialCheck(_ plan: TrialPlan, done: Bool) {
        if let existing = trialCheck(plan) {
            existing.done = done
        } else {
            modelContext.insert(TrialCheckEntry(planId: plan.id, day: selectedDay, done: done))
        }
        try? modelContext.save()
    }

    private func illnessColor(_ check: IllnessCheck) -> Color {
        switch check {
        case .healthy: return .green
        case .aboveNeck: return .orange
        case .belowNeckOrSystemic: return .red
        }
    }

    private var optionalSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Zusätzliche Abendfragen").font(.headline)
            Toggle(OptionalJournalItem.lateMeal.displayName, isOn: $showsLateMeal)
            Toggle(OptionalJournalItem.caffeineAfter14.displayName, isOn: $showsCaffeine)
            Toggle(OptionalJournalItem.screenInBed.displayName, isOn: $showsScreen)
            Text("Später für die Auswertung gegen Schlaf und HRV.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 340)
    }

    // MARK: Einheiten

    private var activitiesOfDay: [Activity] {
        viewModel.activities
            .filter { calendar.isDate($0.start, inSameDayAs: selectedDay) }
            .sorted { $0.start < $1.start }
    }

    /// Unbewertete Einheiten der letzten 7 Tage an anderen Tagen.
    private var openElsewhere: [Activity] {
        let since = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        return JournalEvaluation.unratedActivities(viewModel.activities, ratings: ratings, since: since)
            .filter { !calendar.isDate($0.start, inSameDayAs: selectedDay) }
    }

    private var sessionsSection: some View {
        let dayActivities = activitiesOfDay
        let rated = Dictionary(ratingEntries.map { ($0.activityId, $0) }, uniquingKeysWith: { first, _ in first })
        return JournalSection(
            title: "Einheiten: Wie anstrengend war es?",
            symbol: "figure.indoor.cycle",
            done: !dayActivities.isEmpty && dayActivities.allSatisfy { rated[$0.id] != nil },
            footnote: "Session-RPE (Foster 2001): Anstrengung der ganzen Einheit, ca. 30 Minuten danach. Last = RPE × Minuten."
        ) {
            if dayActivities.isEmpty {
                Text("Keine Garmin-Aktivität an diesem Tag.")
                    .foregroundStyle(.secondary)
            }
            ForEach(dayActivities) { activity in
                sessionRow(activity, rating: rated[activity.id])
            }
            if !openElsewhere.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Noch offen").font(.headline)
                    ForEach(openElsewhere) { activity in
                        Button {
                            selectedDay = calendar.startOfDay(for: activity.start)
                        } label: {
                            Text("\(activity.start.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits))): \(activity.type.displayName), \(activity.durationMinutes) min")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private func sessionRow(_ activity: Activity, rating: SessionRatingEntry?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(activity.type.displayName).font(.headline)
                Text("\(activity.start.formatted(date: .omitted, time: .shortened)) · \(activity.durationMinutes) min")
                    .foregroundStyle(.secondary)
                Spacer()
                if let rating {
                    Text("Last \(rating.rating.load) AU")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            ScaleButtons(
                values: SessionRating.range,
                selected: rating?.rpe,
                tint: { Color.burden($0, alertFrom: 7, cautionFrom: 5) }
            ) { value in
                rate(activity, rpe: value, existing: rating)
            }
            if let rating {
                Text("RPE \(rating.rpe): \(SessionRating.label(for: rating.rpe))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func rate(_ activity: Activity, rpe: Int, existing: SessionRatingEntry?) {
        if let existing {
            existing.rpe = rpe
            existing.durationMinutes = activity.durationMinutes
            existing.ratedAt = Date()
        } else {
            modelContext.insert(SessionRatingEntry(activity: activity, rpe: rpe))
        }
        try? modelContext.save()
    }

    // MARK: Speichern

    private func editEntry(_ change: (JournalEntry) -> Void) {
        let target: JournalEntry
        if let entry {
            target = entry
        } else {
            target = JournalEntry(day: selectedDay)
            modelContext.insert(target)
        }
        change(target)
        try? modelContext.save()
    }
}

/// Abschnitt mit Titel, Erledigt-Haken und Quellenhinweis.
private struct JournalSection<Content: View>: View {
    let title: String
    let symbol: String
    let done: Bool
    let footnote: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: symbol).font(.title3.weight(.semibold))
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? .green : .secondary)
                    .accessibilityLabel(done ? "Erledigt" : "Offen")
            }
            content
            Text(footnote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
    }
}

#Preview {
    JournalView(viewModel: DashboardViewModel(source: TestDataSource()))
        .modelContainer(for: [JournalEntry.self, SessionRatingEntry.self, GoalsRecord.self, TrialCheckEntry.self], inMemory: true)
        .frame(width: 900, height: 900)
}
