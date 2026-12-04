import Foundation

/// Prüft die Ziele beim Eingeben: Ist das Tempo bis zum Zieltermin gesund, passen die Werte zusammen?
public enum GoalCheck {
    public struct WeightPace: Sendable, Equatable {
        public var weeks: Double
        public var kgPerWeek: Double
        /// Bezogen auf das aktuelle Gewicht (bzw. Startgewicht).
        public var percentPerWeek: Double
        public var assessment: Assessment
        public var text: String
    }

    public enum Assessment: Sendable, Equatable {
        /// 0,5–1 % pro Woche.
        case recommended
        /// Unter 0,5 %: langsam, aber gut haltbar.
        case gentle
        /// Über 1 %: zu schnell, Muskelverlust wahrscheinlicher.
        case tooFast
        /// Zieltermin liegt nicht in der Zukunft.
        case invalid
    }

    /// Nötiges Tempo, um vom aktuellen Gewicht (7-Tage-Schnitt, sonst Startgewicht) bis zum Zieltermin am Ziel zu sein.
    public static func weightPace(_ goal: WeightGoal, currentKg: Double? = nil, today: Date, calendar: Calendar = .germanWeek) -> WeightPace? {
        guard let targetDate = goal.targetDate else { return nil }
        let from = currentKg ?? goal.startKg
        let remaining = from - goal.goalKg
        guard remaining > 0 else { return nil }
        let start = calendar.startOfDay(for: today)
        let end = calendar.startOfDay(for: targetDate)
        let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        guard days > 0 else {
            return WeightPace(weeks: 0, kgPerWeek: 0, percentPerWeek: 0, assessment: .invalid,
                              text: "Der Zieltermin muss in der Zukunft liegen.")
        }
        let weeks = Double(days) / 7
        let kgPerWeek = remaining / weeks
        let percent = kgPerWeek / from * 100
        let range = WeightGoal.recommendedWeeklyLossPercent
        let assessment: Assessment
        let verdict: String
        if percent > range.upperBound {
            assessment = .tooFast
            verdict = "schneller als empfohlen (max. 1 %) – Termin später legen oder Ziel anpassen"
        } else if percent < range.lowerBound {
            assessment = .gentle
            verdict = "unter 0,5 % – langsam, dafür gut haltbar"
        } else {
            assessment = .recommended
            verdict = "im empfohlenen Bereich 0,5–1 %"
        }
        let text = "Nötig: \(GermanFormat.decimal(kgPerWeek, fractionDigits: 2)) kg/Woche "
            + "(\(GermanFormat.decimal(percent, fractionDigits: 2)) % KG) über \(GermanFormat.decimal(weeks)) Wochen – \(verdict)"
        return WeightPace(weeks: weeks, kgPerWeek: kgPerWeek, percentPerWeek: percent, assessment: assessment, text: text)
    }

    /// Eingabefehler, die das Speichern verhindern.
    public static func problems(_ settings: GoalSettings) -> [String] {
        var problems: [String] = []
        let w = settings.weight
        if !(30...300).contains(w.startKg) { problems.append("Startgewicht bitte zwischen 30 und 300 kg angeben.") }
        if !(30...300).contains(w.goalKg) { problems.append("Zielgewicht bitte zwischen 30 und 300 kg angeben.") }
        if let target = w.targetDate, target <= w.startDate { problems.append("Der Zieltermin muss nach dem Startdatum liegen.") }
        let h = settings.habits
        if let sleep = h.sleepHours, !(4...12).contains(sleep) { problems.append("Schlafziel bitte zwischen 4 und 12 Stunden.") }
        if let steps = h.dailySteps, steps <= 0 { problems.append("Schrittziel muss größer als 0 sein.") }
        if let sessions = h.trainerSessionsPerWeek, !(1...14).contains(sessions) { problems.append("Rollentrainer: 1 bis 14 Einheiten pro Woche.") }
        if let ml = h.hydrationMl, !(500...6000).contains(ml) { problems.append("Trinkmenge bitte zwischen 0,5 und 6 l.") }
        if let event = settings.event, event.name.trimmingCharacters(in: .whitespaces).isEmpty {
            problems.append("Bitte dem Event einen Namen geben.")
        }
        let blank: (String) -> Bool = { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        if settings.trialPlans.contains(where: { blank($0.situation) || blank($0.action) }) {
            problems.append("Jeder Wenn-dann-Plan braucht ein „Wenn“ und ein „Dann“.")
        }
        return problems
    }
}
