import SwiftUI
import HealthCore

/// Formular der Zielabfrage. Wird beim ersten Start („Ziele einrichten“) und zum Ändern genutzt.
struct GoalsEditor: View {
    enum Purpose { case setup, edit }

    let purpose: Purpose
    let currentWeightKg: Double?
    let onSave: (GoalSettings) -> Void
    var onCancel: (() -> Void)?

    @State private var draft: GoalSettings
    private let calendar = Calendar.germanWeek

    init(purpose: Purpose, settings: GoalSettings, currentWeightKg: Double?, onSave: @escaping (GoalSettings) -> Void, onCancel: (() -> Void)? = nil) {
        self.purpose = purpose
        self.currentWeightKg = currentWeightKg
        self.onSave = onSave
        self.onCancel = onCancel
        _draft = State(initialValue: settings)
    }

    private var problems: [String] { GoalCheck.problems(draft) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if purpose == .setup {
                    Section {
                        Text("Drei Ebenen: Gewicht, Pflicht-Gewohnheiten und optional ein Leistungsziel oder Event. Vorbelegt mit deinem Planungsstand – alles lässt sich später unter „Ziele“ ändern.")
                            .foregroundStyle(.secondary)
                    }
                }
                weightSection
                habitsSection
                extraSection
                TrialPlansSection(plans: $draft.trialPlans)
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if let problem = problems.first {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                Spacer()
                if let onCancel {
                    Button("Abbrechen", role: .cancel, action: onCancel)
                        .keyboardShortcut(.cancelAction)
                }
                Button(purpose == .setup ? "Ziele übernehmen" : "Sichern") { onSave(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!problems.isEmpty)
            }
            .padding(14)
        }
        .frame(minWidth: 620, idealWidth: 680, minHeight: 640, idealHeight: 760)
    }

    // MARK: Ebene 1: Gewicht

    private var weightSection: some View {
        Section {
            LabeledContent("Startgewicht") {
                KilogramField(value: $draft.weight.startKg)
            }
            DatePicker("Gestartet am", selection: $draft.weight.startDate, displayedComponents: .date)
            LabeledContent("Zielgewicht") {
                KilogramField(value: $draft.weight.goalKg)
            }
            Toggle("Zieltermin", isOn: optionalBinding($draft.weight.targetDate, default: calendar.date(byAdding: .month, value: 4, to: Date()) ?? Date()))
            if draft.weight.targetDate != nil {
                DatePicker("Ziel erreichen bis", selection: unwrapped($draft.weight.targetDate, fallback: Date()), displayedComponents: .date)
            }
            if let pace = GoalCheck.weightPace(draft.weight, currentKg: currentWeightKg, today: Date(), calendar: calendar) {
                Label(pace.text, systemImage: pace.assessment.symbol)
                    .foregroundStyle(pace.assessment.color)
            }
        } header: {
            Text("1 · Gewichtsziel")
        } footer: {
            Text("Empfohlen: 0,5–1 % Körpergewicht pro Woche, damit möglichst wenig Muskelmasse verloren geht (\(WeightGoal.source)).\(currentWeightKg.map { " Tempo gerechnet ab deinem aktuellen 7-Tage-Schnitt von \(GermanFormat.decimal($0)) kg." } ?? "")")
        }
    }

    // MARK: Ebene 2: Pflicht-Gewohnheiten

    private var habitsSection: some View {
        Section {
            HabitRow(title: "Schlaf Ø 7 Tage", isOn: optionalBinding($draft.habits.sleepHours, default: 7.5)) {
                Stepper(value: unwrapped($draft.habits.sleepHours, fallback: 7.5), in: 4...12, step: 0.25) {
                    Text(GermanFormat.hoursMinutes(seconds: Int((draft.habits.sleepHours ?? 7.5) * 3600)))
                }
            }
            HabitRow(title: "Schritte Ø pro Tag", isOn: optionalBinding($draft.habits.dailySteps, default: 8_000)) {
                Stepper(value: unwrapped($draft.habits.dailySteps, fallback: 8_000), in: 1_000...30_000, step: 500) {
                    Text(GermanFormat.integer(draft.habits.dailySteps ?? 8_000))
                }
            }
            HabitRow(title: "Rollentrainer pro Woche", isOn: optionalBinding($draft.habits.trainerSessionsPerWeek, default: 2)) {
                Stepper(value: unwrapped($draft.habits.trainerSessionsPerWeek, fallback: 2), in: 1...14) {
                    Text("\(draft.habits.trainerSessionsPerWeek ?? 2) Einheiten")
                }
            }
            HabitRow(title: "Trinkmenge pro Tag", isOn: optionalBinding($draft.habits.hydrationMl, default: 2_500)) {
                Stepper(value: unwrapped($draft.habits.hydrationMl, fallback: 2_500), in: 500...6_000, step: 250) {
                    Text(GermanFormat.liters(milliliters: draft.habits.hydrationMl ?? 2_500))
                }
            }
            Toggle("Kein Saft (täglicher Haken)", isOn: $draft.habits.noJuice)
        } header: {
            Text("2 · Pflicht-Gewohnheiten")
        } footer: {
            Text("Abgeschaltete Gewohnheiten verschwinden vom Dashboard. Orientierung: Schlaf 7–9 h für Erwachsene (Hirshkowitz et al. 2015, Sleep Health 1:40–43); Sterberisiko sinkt bis etwa 8.000–10.000 Schritte pro Tag (unter 60 Jahren) bzw. 6.000–8.000 (ab 60) (Paluch et al. 2022, Lancet Public Health 7:e219–e228); Wasser gesamt 2,5 l/Tag für Männer inkl. Essen (EFSA 2010).")
        }
    }

    // MARK: Ebene 3: Leistung oder Event

    private enum Extra: Hashable { case none, performance, event }

    private var extra: Binding<Extra> {
        Binding {
            if draft.event != nil { return .event }
            if draft.performance != nil { return .performance }
            return .none
        } set: { newValue in
            switch newValue {
            case .none:
                draft.performance = nil
                draft.event = nil
            case .performance:
                draft.event = nil
                if draft.performance == nil { draft.performance = PerformanceGoal(kind: .ftp) }
            case .event:
                draft.performance = nil
                if draft.event == nil {
                    draft.event = EventGoal(name: "", date: calendar.date(byAdding: .month, value: 3, to: Date()) ?? Date())
                }
            }
        }
    }

    private var extraSection: some View {
        Section {
            Picker("Zusatzziel", selection: extra) {
                Text("Keins").tag(Extra.none)
                Text("Leistungsziel").tag(Extra.performance)
                Text("Event").tag(Extra.event)
            }
            .pickerStyle(.segmented)

            if draft.performance != nil {
                performanceFields
            }
            if draft.event != nil {
                TextField("Event", text: unwrappedEvent(\.name), prompt: Text("z. B. Halbmarathon Münster"))
                DatePicker("Datum", selection: unwrappedEvent(\.date), displayedComponents: .date)
            }
            Label(draft.mode(on: Date()).description, systemImage: draft.mode(on: Date()) == .competition ? "flag.checkered" : "heart")
                .foregroundStyle(.secondary)
        } header: {
            Text("3 · Leistung oder Event (optional)")
        }
    }

    @ViewBuilder
    private var performanceFields: some View {
        let kind = draft.performance?.kind ?? .ftp
        Picker("Art", selection: unwrappedPerformance(\.kind)) {
            ForEach(PerformanceGoal.Kind.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        if kind == .other {
            TextField("Bezeichnung", text: unwrappedPerformance(\.title), prompt: Text("z. B. 10 Klimmzüge"))
        }
        LabeledContent("Aktuell") { PerformanceValueField(kind: kind, value: unwrappedPerformance(\.currentValue)) }
        LabeledContent("Ziel") { PerformanceValueField(kind: kind, value: unwrappedPerformance(\.targetValue)) }
        Toggle("Zieltermin", isOn: optionalBinding(unwrappedPerformance(\.targetDate), default: calendar.date(byAdding: .month, value: 3, to: Date()) ?? Date()))
        if draft.performance?.targetDate != nil {
            DatePicker("Bis", selection: unwrapped(unwrappedPerformance(\.targetDate), fallback: Date()), displayedComponents: .date)
        }
        Label("Folge: \(draft.performance?.weeklyConsequence ?? "")", systemImage: "calendar.badge.clock")
            .foregroundStyle(.secondary)
    }

    // MARK: Bindings

    private func unwrappedPerformance<Value>(_ keyPath: WritableKeyPath<PerformanceGoal, Value>) -> Binding<Value> {
        Binding {
            (draft.performance ?? PerformanceGoal(kind: .ftp))[keyPath: keyPath]
        } set: { newValue in
            var goal = draft.performance ?? PerformanceGoal(kind: .ftp)
            goal[keyPath: keyPath] = newValue
            draft.performance = goal
        }
    }

    private func unwrappedEvent<Value>(_ keyPath: WritableKeyPath<EventGoal, Value>) -> Binding<Value> {
        Binding {
            (draft.event ?? EventGoal(name: "", date: Date()))[keyPath: keyPath]
        } set: { newValue in
            var event = draft.event ?? EventGoal(name: "", date: Date())
            event[keyPath: keyPath] = newValue
            draft.event = event
        }
    }
}

// MARK: - Bausteine

/// Schalter „an/aus“ für einen optionalen Wert; beim Einschalten gilt `default`.
func optionalBinding<Value>(_ binding: Binding<Value?>, default defaultValue: Value) -> Binding<Bool> {
    Binding {
        binding.wrappedValue != nil
    } set: { isOn in
        binding.wrappedValue = isOn ? (binding.wrappedValue ?? defaultValue) : nil
    }
}

func unwrapped<Value>(_ binding: Binding<Value?>, fallback: Value) -> Binding<Value> {
    Binding {
        binding.wrappedValue ?? fallback
    } set: { binding.wrappedValue = $0 }
}

private struct HabitRow<Control: View>: View {
    let title: String
    let isOn: Binding<Bool>
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack {
            Toggle(title, isOn: isOn)
            Spacer()
            if isOn.wrappedValue {
                control().fixedSize()
            } else {
                Text("aus").foregroundStyle(.secondary)
            }
        }
    }
}

private struct KilogramField: View {
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 4) {
            TextField("kg", value: $value, format: .number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE")))
                .multilineTextAlignment(.trailing)
                .frame(width: 70)
            Text("kg")
        }
    }
}

/// FTP in Watt, 5 km als „mm:ss“, eigenes Ziel als Zahl.
private struct PerformanceValueField: View {
    let kind: PerformanceGoal.Kind
    @Binding var value: Double?

    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            TextField(kind == .fiveK ? "mm:ss" : "Wert", text: $text)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                .onSubmit(commit)
                .onChange(of: text) { _, _ in commit() }
            if kind == .ftp { Text("W") }
            if kind == .fiveK { Text("min") }
        }
        .onAppear(perform: load)
        .onChange(of: kind) { _, _ in load() }
    }

    private func load() {
        guard let value else { text = ""; return }
        switch kind {
        case .fiveK:
            let seconds = Int(value.rounded())
            text = "\(seconds / 60):" + String(format: "%02d", seconds % 60)
        default:
            text = GermanFormat.decimal(value, fractionDigits: value.rounded() == value ? 0 : 1)
        }
    }

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { value = nil; return }
        if kind == .fiveK {
            let parts = trimmed.split(separator: ":")
            if parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]), (0..<60).contains(seconds) {
                value = Double(minutes * 60 + seconds)
            }
        } else if let number = Double(trimmed.replacingOccurrences(of: ",", with: ".")) {
            value = number
        }
    }
}

extension GoalCheck.Assessment {
    var symbol: String {
        switch self {
        case .recommended: return "checkmark.circle.fill"
        case .gentle: return "tortoise.fill"
        case .tooFast: return "exclamationmark.triangle.fill"
        case .invalid: return "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .recommended: return .green
        case .gentle: return .secondary
        case .tooFast, .invalid: return .orange
        }
    }
}

extension TrainingMode {
    var description: String {
        switch self {
        case .health: return "Gesundheitsmodus: kein Wettkampf geplant, Steuerung nach Gesundheit und Gewohnheiten."
        case .competition: return "Wettkampfmodus bis zum Event: Training wird später darauf ausgerichtet."
        }
    }
}
