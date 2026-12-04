import Foundation

/// Alle Ziele aus der Zielabfrage (Einrichten, jederzeit änderbar). Drei Ebenen:
/// 1. Gewichtsziel, 2. Pflicht-Gewohnheiten, 3. optional Leistungsziel oder Event.
/// Dazu offene Probier-Ziele als Wenn-dann-Pläne (Swann et al. 2023).
public struct GoalSettings: Sendable, Equatable, Codable {
    public var weight: WeightGoal
    public var habits: HabitGoals
    public var performance: PerformanceGoal?
    public var event: EventGoal?
    public var trialPlans: [TrialPlan]
    /// Körperdaten für das Ernährungsziel. `nil`, solange sie nicht eingegeben sind (ältere Datensätze haben sie nicht).
    public var nutrition: NutritionProfile?

    public init(weight: WeightGoal, habits: HabitGoals = HabitGoals(), performance: PerformanceGoal? = nil, event: EventGoal? = nil, trialPlans: [TrialPlan] = [], nutrition: NutritionProfile? = nil) {
        self.weight = weight
        self.habits = habits
        self.performance = performance
        self.event = event
        self.trialPlans = trialPlans
        self.nutrition = nutrition
    }

    /// Vorschlag beim ersten Start: die Werte aus dem Planungsstand vom 04.12.2026.
    public static func initialSuggestion(today: Date, calendar: Calendar = .germanWeek) -> GoalSettings {
        let start = calendar.startOfDay(for: today)
        let april30 = calendar.date(from: DateComponents(year: 2027, month: 4, day: 30))
        return GoalSettings(
            weight: WeightGoal(
                startKg: 95, startDate: start, goalKg: 85,
                targetDate: april30.flatMap { $0 > start ? $0 : nil }
            )
        )
    }

    /// Gesundheitsmodus, solange kein Event in der Zukunft eingetragen ist.
    public func mode(on today: Date, calendar: Calendar = .germanWeek) -> TrainingMode {
        guard let event, calendar.startOfDay(for: event.date) >= calendar.startOfDay(for: today) else { return .health }
        return .competition
    }

    /// Zielwerte für das Dashboard. Abgeschaltete Gewohnheiten blenden ihre Kachel aus.
    public var targets: Targets {
        var targets = Targets()
        targets.startWeightKg = weight.startKg
        targets.goalWeightKg = weight.goalKg
        targets.weeklyLossPercent = WeightGoal.recommendedWeeklyLossPercent
        var hidden: Set<TileKind> = []
        if let value = habits.sleepHours { targets.sleepHours = value } else { hidden.insert(.sleep) }
        if let value = habits.dailySteps { targets.dailySteps = value } else { hidden.insert(.steps) }
        if let value = habits.trainerSessionsPerWeek { targets.trainerSessionsPerWeek = value } else { hidden.insert(.trainer) }
        if let value = habits.hydrationMl { targets.hydrationMl = value } else { hidden.insert(.hydration) }
        if !habits.noJuice { hidden.insert(.noJuice) }
        targets.hiddenTiles = hidden
        return targets
    }
}

public enum TrainingMode: String, Sendable, Equatable, Codable {
    case health, competition

    public var displayName: String {
        switch self {
        case .health: return "Gesundheitsmodus"
        case .competition: return "Wettkampfmodus"
        }
    }
}

// MARK: - Ebene 1: Gewicht

public struct WeightGoal: Sendable, Equatable, Codable {
    /// Gewicht beim Festlegen des Ziels (Basis für den Fortschrittsbalken).
    public var startKg: Double
    public var startDate: Date
    public var goalKg: Double
    /// Optionaler Zieltermin. Daraus ergibt sich das nötige Tempo.
    public var targetDate: Date?

    /// Empfohlene Abnahme in % Körpergewicht pro Woche (Helms et al. 2014: 0,5–1 %).
    public static let recommendedWeeklyLossPercent: ClosedRange<Double> = 0.5...1.0
    public static let source = "Helms et al. 2014, J Int Soc Sports Nutr 11:20"

    public init(startKg: Double, startDate: Date, goalKg: Double, targetDate: Date? = nil) {
        self.startKg = startKg
        self.startDate = startDate
        self.goalKg = goalKg
        self.targetDate = targetDate
    }
}

// MARK: - Ebene 2: Pflicht-Gewohnheiten

/// `nil` bzw. `false` heißt: Gewohnheit ist abgeschaltet.
public struct HabitGoals: Sendable, Equatable, Codable {
    public var sleepHours: Double?
    public var dailySteps: Int?
    public var trainerSessionsPerWeek: Int?
    public var hydrationMl: Int?
    public var noJuice: Bool

    public init(sleepHours: Double? = 7.5, dailySteps: Int? = 8_000, trainerSessionsPerWeek: Int? = 2, hydrationMl: Int? = 2_500, noJuice: Bool = true) {
        self.sleepHours = sleepHours
        self.dailySteps = dailySteps
        self.trainerSessionsPerWeek = trainerSessionsPerWeek
        self.hydrationMl = hydrationMl
        self.noJuice = noJuice
    }
}

// MARK: - Ebene 3: Leistung oder Event (optional)

public struct PerformanceGoal: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, CaseIterable, Codable {
        case ftp, fiveK, other

        public var displayName: String {
            switch self {
            case .ftp: return "FTP (Rad)"
            case .fiveK: return "5-km-Zeit"
            case .other: return "Eigenes Ziel"
            }
        }

        /// Größere Werte sind besser (FTP) oder kleinere (Laufzeit).
        public var higherIsBetter: Bool { self != .fiveK }
    }

    public var kind: Kind
    /// Bezeichnung bei „Eigenes Ziel“, z. B. „10 Klimmzüge“.
    public var title: String
    /// FTP in Watt, 5 km in Sekunden, eigenes Ziel als freie Zahl.
    public var currentValue: Double?
    public var targetValue: Double?
    public var targetDate: Date?

    public init(kind: Kind, title: String = "", currentValue: Double? = nil, targetValue: Double? = nil, targetDate: Date? = nil) {
        self.kind = kind
        self.title = title
        self.currentValue = currentValue
        self.targetValue = targetValue
        self.targetDate = targetDate
    }

    public var displayTitle: String {
        kind == .other && !title.trimmingCharacters(in: .whitespaces).isEmpty ? title : kind.displayName
    }

    public func format(_ value: Double) -> String {
        switch kind {
        case .ftp: return "\(Int(value.rounded())) W"
        case .fiveK:
            let seconds = Int(value.rounded())
            return "\(seconds / 60):" + String(format: "%02d", seconds % 60) + " min"
        case .other: return GermanFormat.decimal(value, fractionDigits: value.rounded() == value ? 0 : 1)
        }
    }

    /// Konsequenz für die Wochenplanung (Konzept: eine gezielte Qualitätseinheit pro Woche).
    public var weeklyConsequence: String {
        switch kind {
        case .ftp: return "1 gezielte Qualitätseinheit pro Woche auf dem Rad (z. B. Sweet-Spot- oder Schwellenintervalle)"
        case .fiveK: return "1 gezielte Qualitätseinheit pro Woche im Laufen (z. B. Tempolauf auf der Bahn)"
        case .other: return "1 gezielte Qualitätseinheit pro Woche für dieses Ziel"
        }
    }
}

public struct EventGoal: Sendable, Equatable, Codable {
    public var name: String
    public var date: Date

    public init(name: String, date: Date) {
        self.name = name
        self.date = date
    }
}

// MARK: - Probier-Ziele

/// Offenes Probier-Ziel als Wenn-dann-Plan („Wenn ich abends nach Hause komme, dann fülle ich die Trinkflasche“).
/// Swann et al. 2023 (Kritik an SMART-Zielen) und 2025 (Review offener Ziele): Für neue Gewohnheiten sind offene,
/// erkundende Ziele mindestens gleich wirksam und erzeugen weniger Druck; Wenn-dann-Pläne helfen beim Umsetzen
/// (Gollwitzer & Sheeran 2006).
public struct TrialPlan: Sendable, Equatable, Codable, Identifiable {
    public enum Status: String, Sendable, Codable {
        case active, kept, ended
    }

    public var id: UUID
    public var situation: String
    public var action: String
    public var startDate: Date
    public var trialWeeks: Int
    public var status: Status

    public init(id: UUID = UUID(), situation: String, action: String, startDate: Date, trialWeeks: Int = 4, status: Status = .active) {
        self.id = id
        self.situation = situation
        self.action = action
        self.startDate = startDate
        self.trialWeeks = trialWeeks
        self.status = status
    }

    public var sentence: String { "Wenn \(situation), dann \(action)." }

    public func reviewDate(calendar: Calendar = .germanWeek) -> Date {
        calendar.date(byAdding: .day, value: trialWeeks * 7, to: calendar.startOfDay(for: startDate)) ?? startDate
    }

    /// Probezeit vorbei, aber noch nicht entschieden (behalten oder beenden).
    public func isReviewDue(on today: Date, calendar: Calendar = .germanWeek) -> Bool {
        status == .active && calendar.startOfDay(for: today) >= reviewDate(calendar: calendar)
    }

    public static let sources = "Swann et al. 2023, Health Psychol Rev 17:211–226 · Swann et al. 2025, Health Psychol Rev 19:344–367 · Gollwitzer & Sheeran 2006, Adv Exp Soc Psychol 38:69–119"
}

// MARK: - Probier-Ziele abhaken (abends im Journal)

/// Abendliche Antwort „Plan heute umgesetzt?“ zu einem Wenn-dann-Plan.
public struct TrialCheck: Sendable, Equatable {
    public var planId: UUID
    /// Tagesbeginn.
    public var day: Date
    public var done: Bool

    public init(planId: UUID, day: Date, done: Bool) {
        self.planId = planId
        self.day = day
        self.done = done
    }
}

/// Umsetzung eines Plans in der Probezeit (bis heute bzw. bis zum Ende der Probezeit).
public struct TrialAdherence: Sendable, Equatable {
    public var daysElapsed: Int
    public var done: Int
    public var answered: Int

    public var quote: Double? { answered > 0 ? Double(done) / Double(answered) : nil }

    public var text: String {
        guard answered > 0 else { return "Noch nicht abgehakt" }
        let open = daysElapsed - answered
        return "Umgesetzt an \(done) von \(answered) erfassten Tagen" + (open > 0 ? " (\(open) ohne Eintrag)" : "")
    }
}

extension TrialPlan {
    /// Im Journal abfragen? Nur laufende Pläne, ab ihrem Starttag.
    public func asksInJournal(on day: Date, calendar: Calendar = .germanWeek) -> Bool {
        status == .active && calendar.startOfDay(for: day) >= calendar.startOfDay(for: startDate)
    }

    public func adherence(_ checks: [TrialCheck], on today: Date, calendar: Calendar = .germanWeek) -> TrialAdherence {
        let start = calendar.startOfDay(for: startDate)
        let lastDay = min(calendar.startOfDay(for: today),
                          calendar.date(byAdding: .day, value: -1, to: reviewDate(calendar: calendar)) ?? today)
        let elapsed = max((calendar.dateComponents([.day], from: start, to: lastDay).day ?? -1) + 1, 0)
        let relevant = checks.filter {
            let day = calendar.startOfDay(for: $0.day)
            return $0.planId == id && day >= start && day <= lastDay
        }
        return TrialAdherence(daysElapsed: elapsed, done: relevant.filter(\.done).count, answered: relevant.count)
    }
}
