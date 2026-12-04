import Foundation

/// Eigene Tagesampel (Konzept Steuerung, 04.12.2026). Regelbasiert und erklärbar:
/// Krankheit entscheidet allein, HRV unter dem Normalband plus erhöhter Ruhepuls ergibt Rot,
/// sonst zählt die Zahl der gelben Signale.
public enum ReadinessColor: String, Sendable, CaseIterable {
    case green, yellowGreen, yellow, red
    /// Kein einziges Signal auswertbar.
    case unknown

    public var displayName: String {
        switch self {
        case .green: return "Grün"
        case .yellowGreen: return "Gelb-Grün"
        case .yellow: return "Gelb"
        case .red: return "Rot"
        case .unknown: return "Keine Bewertung"
        }
    }

    /// Empfehlung für den Tag (Gesundheitsmodus).
    public var advice: String {
        switch self {
        case .green: return "Plan wie vorgesehen, Intensität erlaubt."
        case .yellowGreen: return "Plan wie vorgesehen, aber ohne Intensität: Tempo/Intervalle → GA1, Kraft mit RPE ≤ 7."
        case .yellow: return "Nur locker: höchstens 45 min GA1 oder Rumpf/Mobilität. Intensität verschieben."
        case .red: return "Ruhetag, nur Alltagsbewegung. Das Schrittziel gilt."
        case .unknown: return "Noch keine Daten für eine Empfehlung."
        }
    }
}

public struct ReadinessSignal: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case illness, hrv, restingHeartRate, sleep, hooper, form

        public var displayName: String {
            switch self {
            case .illness: return "Krankheit"
            case .hrv: return "HRV-Trend"
            case .restingHeartRate: return "Ruhepuls"
            case .sleep: return "Schlaf"
            case .hooper: return "Hooper-Index"
            case .form: return "Form"
            }
        }

        public var source: String {
            switch self {
            case .illness: return "Neck-Check (Eichner 1993)"
            case .hrv: return "Plews et al. 2013; Kiviniemi et al. 2007"
            case .restingHeartRate: return "Plews et al. 2013, Schwelle +5/min als Praxiswert"
            case .sleep: return "Watson et al. 2015 (≥ 7 h)"
            case .hooper: return "Hooper & Mackinnon 1995; Saw et al. 2016"
            case .form: return "Banister 1975, TrainingPeaks PMC; Schwelle 30 % als Praxiswert"
            }
        }
    }

    public enum Level: Int, Sendable, Comparable {
        /// Nicht auswertbar (fehlende Daten oder Anlaufphase).
        case unavailable = 0
        case ok = 1
        case warning = 2
        case critical = 3

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var kind: Kind
    public var level: Level
    /// Kurzer Messwert, z. B. „Ø 3,85 · Band 3,80–3,95“.
    public var value: String
    /// Erklärung in einem Satz.
    public var explanation: String

    public var id: Kind { kind }
}

public struct ReadinessAssessment: Sendable, Equatable {
    public var color: ReadinessColor
    public var signals: [ReadinessSignal]
    /// Zusatzhinweise (Anlaufphase, Alkohol als Erklärung, fehlende RPE).
    public var notes: [String]

    public var warnings: [ReadinessSignal] { signals.filter { $0.level == .warning } }
    public var criticals: [ReadinessSignal] { signals.filter { $0.level == .critical } }
    public var evaluated: [ReadinessSignal] { signals.filter { $0.level != .unavailable } }

    public func signal(_ kind: ReadinessSignal.Kind) -> ReadinessSignal? { signals.first { $0.kind == kind } }

    /// Kurze Begründung für die Kachel, z. B. „Auslöser: Schlaf, Hooper-Index“.
    public var trigger: String {
        let relevant = criticals.isEmpty ? warnings : criticals
        if color == .unknown { return "Zu wenig Daten" }
        if relevant.isEmpty { return "Kein Warnsignal (\(evaluated.count) von \(signals.count) Prüfungen auswertbar)" }
        return "Auslöser: " + relevant.map(\.kind.displayName).joined(separator: ", ")
    }
}

public struct ReadinessInput: Sendable {
    public var today: Date
    public var days: [DailyMetrics]
    public var journal: [JournalDay]
    public var ratings: [SessionRating]
    public var activities: [Activity]
    public var calendar: Calendar

    public init(today: Date, days: [DailyMetrics], journal: [JournalDay], ratings: [SessionRating], activities: [Activity], calendar: Calendar) {
        self.today = today
        self.days = days
        self.journal = journal
        self.ratings = ratings
        self.activities = activities
        self.calendar = calendar
    }
}

public enum DailyReadiness {
    // HRV (Plews et al. 2013): ln(RMSSD), 7-Tage-Mittel gegen Normalband aus 60 Tagen ± 0,5 SD.
    public static let hrvBandDays = 60
    public static let hrvBandMinimumValues = 28
    public static let hrvBandWidthSD = 0.5
    public static let hrvRollingDays = 7
    public static let hrvRollingMinimumValues = 4
    // Ruhepuls: heute minus Mittel der 30 Vortage.
    public static let restingBaselineDays = 30
    public static let restingBaselineMinimumValues = 14
    public static let restingWarningDelta = 5
    // Schlaf (Watson et al. 2015).
    public static let sleepLastNightMinimumHours = 6.0
    public static let sleepThreeNightMinimumHours = 7.0

    /// Bewertung des Morgens von `input.today`.
    public static func assess(_ input: ReadinessInput) -> ReadinessAssessment {
        let cal = input.calendar
        let today = cal.startOfDay(for: input.today)
        let byDay = Dictionary(input.days.map { (cal.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { _, latest in latest })
        let journalByDay = Dictionary(input.journal.map { (cal.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { _, latest in latest })
        func offset(_ days: Int) -> Date { cal.date(byAdding: .day, value: -days, to: today) ?? today }

        var notes: [String] = []

        let illness = illnessSignal(journalByDay, today: today, yesterday: offset(1))
        let hrvResult = hrvSignal(byDay, offset: offset)
        let resting = restingSignal(byDay, offset: offset)
        let sleep = sleepSignal(byDay, offset: offset)
        let hooper = hooperSignal(input.journal, today: today, calendar: cal)
        let load = TrainingLoad.status(input.ratings, on: today, calendar: cal)
        let form = formSignal(load)

        var hrv = hrvResult
        var restingHR = resting
        // Rot: HRV-Trend unter dem Band UND Ruhepuls ≥ +5 (Konzept Steuerung).
        let physiologicalRed = hrv.level == .warning && restingHR.level == .warning
        if physiologicalRed {
            hrv.level = .critical
            restingHR.level = .critical
        }

        let signals = [illness, hrv, restingHR, sleep, hooper, form]

        // Alkohol erklärt einen HRV-/Ruhepuls-Ausschlag, ändert die Ampel aber nicht.
        if let drinks = journalByDay[offset(1)]?.alcoholDrinks, drinks > 0, hrv.level >= .warning || restingHR.level >= .warning {
            notes.append("Gestern Abend \(drinks) \(drinks == 1 ? "Glas" : "Gläser") Alkohol: erklärt den HRV-/Ruhepuls-Ausschlag vermutlich (Pietilä et al. 2018). Die Ampel bleibt trotzdem, damit sie ehrlich ist.")
        }
        if hrv.level == .unavailable {
            notes.append("HRV-Normalband im Aufbau: Es braucht \(hrvBandMinimumValues) Nächte in \(hrvBandDays) Tagen. Bis dahin steuern Schlaf, Hooper, Ruhepuls und Krankheit.")
        }
        if let load, load.isWarmingUp {
            notes.append("Form im Aufbau: Session-RPE seit \(load.daysOfData) \(load.daysOfData == 1 ? "Tag" : "Tagen") erfasst, belastbar ab \(TrainingLoad.minimumDays) Tagen.")
        }
        let unrated = JournalEvaluation.unratedActivities(input.activities, ratings: input.ratings, since: offset(6), until: input.today)
        if !unrated.isEmpty {
            notes.append("\(unrated.count) \(unrated.count == 1 ? "Einheit" : "Einheiten") der letzten 7 Tage ohne Session-RPE: Last und Form sind unvollständig (Journal).")
        }

        let color: ReadinessColor
        if signals.allSatisfy({ $0.level == .unavailable }) {
            color = .unknown
        } else if illness.level == .critical || physiologicalRed {
            color = .red
        } else {
            switch signals.filter({ $0.level == .warning }).count {
            case 0: color = .green
            case 1: color = .yellowGreen
            default: color = .yellow
            }
        }
        return ReadinessAssessment(color: color, signals: signals, notes: notes)
    }

    // MARK: - Einzelsignale

    static func illnessSignal(_ journal: [Date: JournalDay], today: Date, yesterday: Date) -> ReadinessSignal {
        // Der jüngste Abend-Check zählt: heute (falls schon erfasst), sonst gestern.
        let entry = journal[today]?.illness.map { ($0, "heute") } ?? journal[yesterday]?.illness.map { ($0, "gestern Abend") }
        guard let (check, when) = entry else {
            return ReadinessSignal(kind: .illness, level: .unavailable, value: "–", explanation: "Kein Abend-Check gestern oder heute.")
        }
        let level: ReadinessSignal.Level
        switch check {
        case .healthy: level = .ok
        case .aboveNeck: level = .warning
        case .belowNeckOrSystemic: level = .critical
        }
        return ReadinessSignal(kind: .illness, level: level, value: check.displayName, explanation: "Stand \(when): \(check.advice)")
    }

    static func hrvSignal(_ byDay: [Date: DailyMetrics], offset: (Int) -> Date) -> ReadinessSignal {
        func lnHRV(_ days: Int) -> Double? {
            byDay[offset(days)]?.hrvOvernightMs.flatMap { $0 > 0 ? Foundation.log($0) : nil }
        }
        // Normalband aus den 60 Tagen vor heute.
        let bandValues = (1...hrvBandDays).compactMap(lnHRV)
        let rolling = (0..<hrvRollingDays).compactMap(lnHRV)
        guard bandValues.count >= hrvBandMinimumValues,
              let bandMean = Statistics.mean(bandValues),
              let sd = Statistics.standardDeviation(bandValues) else {
            return ReadinessSignal(kind: .hrv, level: .unavailable, value: "Anlaufphase",
                                   explanation: "Normalband im Aufbau (\(bandValues.count) von \(hrvBandMinimumValues) Nächten).")
        }
        let lower = bandMean - hrvBandWidthSD * sd
        let upper = bandMean + hrvBandWidthSD * sd
        guard rolling.count >= hrvRollingMinimumValues, let mean7 = Statistics.mean(rolling) else {
            return ReadinessSignal(kind: .hrv, level: .unavailable, value: "–",
                                   explanation: "Zu wenige HRV-Nächte in den letzten 7 Tagen (\(rolling.count) von mind. \(hrvRollingMinimumValues)).")
        }
        let ms = { (value: Double) in "\(Int(Foundation.exp(value).rounded())) ms" }
        let value = "Ø 7 T \(ms(mean7)) · Band \(ms(lower))–\(ms(upper))"
        if mean7 < lower {
            return ReadinessSignal(kind: .hrv, level: .warning, value: value,
                                   explanation: "7-Tage-Mittel unter deinem Normalband: Das Nervensystem ist weniger erholt.")
        }
        let position = mean7 > upper ? "über" : "im"
        return ReadinessSignal(kind: .hrv, level: .ok, value: value, explanation: "7-Tage-Mittel \(position) Normalband.")
    }

    static func restingSignal(_ byDay: [Date: DailyMetrics], offset: (Int) -> Date) -> ReadinessSignal {
        let baselineValues = (1...restingBaselineDays).compactMap { byDay[offset($0)]?.restingHeartRate.map(Double.init) }
        guard let current = byDay[offset(0)]?.restingHeartRate else {
            return ReadinessSignal(kind: .restingHeartRate, level: .unavailable, value: "–", explanation: "Heute noch kein Ruhepuls.")
        }
        guard baselineValues.count >= restingBaselineMinimumValues, let baseline = Statistics.mean(baselineValues) else {
            return ReadinessSignal(kind: .restingHeartRate, level: .unavailable, value: "\(current) bpm",
                                   explanation: "Basis im Aufbau (\(baselineValues.count) von \(restingBaselineMinimumValues) Tagen).")
        }
        let delta = current - Int(baseline.rounded())
        let value = "\(current) bpm (\(GermanFormat.signedInteger(delta)) zur 30-Tage-Basis \(Int(baseline.rounded())))"
        if delta >= restingWarningDelta {
            return ReadinessSignal(kind: .restingHeartRate, level: .warning, value: value,
                                   explanation: "Mindestens \(restingWarningDelta) Schläge über deiner Basis.")
        }
        return ReadinessSignal(kind: .restingHeartRate, level: .ok, value: value, explanation: "Im üblichen Bereich.")
    }

    static func sleepSignal(_ byDay: [Date: DailyMetrics], offset: (Int) -> Date) -> ReadinessSignal {
        guard let lastNight = byDay[offset(0)]?.sleepSeconds else {
            return ReadinessSignal(kind: .sleep, level: .unavailable, value: "–", explanation: "Für letzte Nacht liegt kein Schlaf vor.")
        }
        let three = (0..<3).compactMap { byDay[offset($0)]?.sleepSeconds.map(Double.init) }
        let mean3 = three.count == 3 ? Statistics.mean(three) : nil
        var value = "Letzte Nacht \(GermanFormat.hoursMinutes(seconds: lastNight))"
        if let mean3 { value += " · Ø 3 Nächte \(GermanFormat.hoursMinutes(seconds: Int(mean3)))" }
        var reasons: [String] = []
        if Double(lastNight) < sleepLastNightMinimumHours * 3600 { reasons.append("letzte Nacht unter 6 h") }
        if let mean3, mean3 < sleepThreeNightMinimumHours * 3600 { reasons.append("3-Nächte-Mittel unter 7 h") }
        if reasons.isEmpty {
            return ReadinessSignal(kind: .sleep, level: .ok, value: value, explanation: "Genug Schlaf für Training.")
        }
        return ReadinessSignal(kind: .sleep, level: .warning, value: value, explanation: reasons.joined(separator: ", ").capitalizedFirst + ".")
    }

    static func hooperSignal(_ journal: [JournalDay], today: Date, calendar: Calendar) -> ReadinessSignal {
        guard let assessment = JournalEvaluation.assessHooper(journal, on: today, calendar: calendar) else {
            return ReadinessSignal(kind: .hooper, level: .unavailable, value: "–", explanation: "Heute noch kein Morgen-Check im Journal.")
        }
        var value = "Summe \(assessment.total)"
        if let baseline = assessment.baseline {
            value += " · Schwelle \(GermanFormat.decimal(baseline.alertThreshold))"
        }
        var reasons: [String] = []
        if assessment.totalElevated { reasons.append("Summe über deinem Mittel + 1 SD") }
        if !assessment.alertItems.isEmpty {
            reasons.append(assessment.alertItems.map(\.displayName).joined(separator: ", ") + " ≥ \(HooperScores.itemAlertThreshold)")
        }
        if reasons.isEmpty {
            let suffix = assessment.baseline == nil ? " Persönliche Basis ab \(JournalEvaluation.baselineMinimumEntries) Einträgen, bis dahin zählen nur Einzelwerte ≥ 6." : ""
            return ReadinessSignal(kind: .hooper, level: .ok, value: value, explanation: "Unauffällig." + suffix)
        }
        return ReadinessSignal(kind: .hooper, level: .warning, value: value, explanation: reasons.joined(separator: "; ").capitalizedFirst + ".")
    }

    static func formSignal(_ load: TrainingLoadStatus?) -> ReadinessSignal {
        guard let load else {
            return ReadinessSignal(kind: .form, level: .unavailable, value: "–", explanation: "Noch keine Einheit mit Session-RPE bewertet.")
        }
        let value = "Fitness \(Int(load.fitness.rounded())) · Ermüdung \(Int(load.fatigue.rounded()))"
        if load.isWarmingUp {
            return ReadinessSignal(kind: .form, level: .unavailable, value: value,
                                   explanation: "Anlaufphase (\(load.daysOfData) von \(TrainingLoad.minimumDays) Tagen).")
        }
        if load.isFatigueHigh {
            return ReadinessSignal(kind: .form, level: .warning, value: value, explanation: "Ermüdung mehr als 30 % über der Fitness.")
        }
        return ReadinessSignal(kind: .form, level: .ok, value: value, explanation: "Ermüdung im vertretbaren Verhältnis zur Fitness.")
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
