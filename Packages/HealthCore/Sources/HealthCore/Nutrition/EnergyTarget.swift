import Foundation

/// Tagesziel für Energie und Eiweiß.
///
/// Bedarf: zuerst Grundumsatz nach Mifflin-St Jeor × PAL. Sobald genug Tage erfasst sind, schätzt die App den
/// tatsächlichen Verbrauch aus gegessenen kcal und Gewichtstrend (Energiebilanz) und ersetzt damit die Formel.
/// Defizit: aus dem Abnahmetempo der Ziele, begrenzt auf 0,5–1 % Körpergewicht pro Woche (Helms et al. 2014).
public struct NutritionTarget: Sendable, Equatable {
    public enum Method: Sendable, Equatable {
        case formula
        case adaptive(days: Int)
    }

    public var kcal: Double
    public var proteinG: Double
    /// Geschätzter Gesamtverbrauch.
    public var maintenanceKcal: Double
    public var bmrKcal: Double
    public var deficitKcal: Double
    public var weeklyLossPercent: Double
    public var method: Method
    /// Kurzbegründung für die Anzeige, Zeile für Zeile.
    public var explanation: [String]
}

public enum EnergyBalance {
    /// Faustwert Energiegehalt von abgebautem Körpergewebe (Wishnofsky 1958). In Wirklichkeit variabel (Hall 2008),
    /// für die Korrektur über einige Wochen aber ausreichend.
    public static let kcalPerKg = 7_700.0
    public static let source = "Mifflin et al. 1990, Am J Clin Nutr 51:241–247 · Frankenfield et al. 2005, J Am Diet Assoc 105:775–789 · Helms et al. 2014 · Hall 2008, Int J Obes 32:573–576"

    /// Mindestens so viele erfasste Tage im Fenster, bevor der Verbrauch aus den Daten geschätzt wird.
    public static let adaptiveMinimumDays = 14
    /// Fenster für die Schätzung.
    public static let adaptiveWindowDays = 28
    /// Mindestanzahl Gewichtsmessungen im Fenster.
    public static let adaptiveMinimumWeights = 8
    /// Ein Tag gilt als erfasst, wenn mindestens dieser Anteil des Ziels eingetragen ist (unvollständige Tage verfälschen sonst die Schätzung).
    public static let completeDayShare = 0.5
    /// Die Datenschätzung darf höchstens so weit von der Formel abweichen (Schutz vor Erfassungslücken).
    public static let adaptiveMaxDeviation = 0.3

    /// Grundumsatz nach Mifflin-St Jeor in kcal/Tag.
    public static func mifflinStJeor(weightKg: Double, heightCm: Double, age: Int, sex: NutritionProfile.Sex) -> Double {
        10 * weightKg + 6.25 * heightCm - 5 * Double(age) + (sex == .male ? 5 : -161)
    }

    /// Steigung (kg pro Tag) einer Ausgleichsgeraden durch die Gewichtswerte. `nil` bei zu wenigen Werten.
    public static func weightSlopePerDay(_ samples: [DatedValue], calendar: Calendar) -> Double? {
        guard samples.count >= 2, let first = samples.map(\.date).min() else { return nil }
        let origin = calendar.startOfDay(for: first)
        let xs = samples.map { Double(calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: $0.date)).day ?? 0) }
        let ys = samples.map(\.value)
        guard let mx = Statistics.mean(xs), let my = Statistics.mean(ys) else { return nil }
        let sxx = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        guard sxx > 0 else { return nil }
        let sxy = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        return sxy / sxx
    }

    /// Verbrauch aus Energiebilanz: Ø gegessen − Gewichtsänderung × 7.700 kcal/kg.
    /// `dailyIntake`: erfasste kcal je Tag (nur vollständige Tage), `weights`: Gewichtsmessungen im selben Fenster.
    public static func observedMaintenance(dailyIntake: [Double], weights: [DatedValue], calendar: Calendar) -> Double? {
        guard dailyIntake.count >= adaptiveMinimumDays, weights.count >= adaptiveMinimumWeights,
              let intake = Statistics.mean(dailyIntake),
              let slope = weightSlopePerDay(weights, calendar: calendar) else { return nil }
        return intake - slope * kcalPerKg
    }

    /// Tagesziel.
    /// - Parameters:
    ///   - currentWeightKg: 7-Tage-Schnitt (sonst Startgewicht der Ziele).
    ///   - intakeByDay: erfasste kcal je Tag (Tagesbeginn → kcal) der letzten Wochen, ohne heute.
    ///   - weights: Gewichtsmessungen der letzten Wochen.
    public static func target(
        goals: GoalSettings,
        profile: NutritionProfile,
        currentWeightKg: Double,
        intakeByDay: [Date: Double] = [:],
        weights: [DatedValue] = [],
        today: Date,
        calendar: Calendar = .germanWeek
    ) -> NutritionTarget {
        let age = profile.age(on: today, calendar: calendar)
        let bmr = mifflinStJeor(weightKg: currentWeightKg, heightCm: profile.heightCm, age: age, sex: profile.sex)
        let formula = bmr * profile.activity.pal
        var lines = [
            "Grundumsatz \(GermanFormat.integer(Int(bmr.rounded()))) kcal (Mifflin-St Jeor: \(GermanFormat.decimal(currentWeightKg)) kg, \(Int(profile.heightCm)) cm, \(age) J.)",
            "× PAL \(GermanFormat.decimal(profile.activity.pal)) = \(GermanFormat.integer(Int(formula.rounded()))) kcal Verbrauch laut Formel (±10 %, Frankenfield 2005)"
        ]

        // Datenbasierte Schätzung aus den letzten 28 Tagen (ohne heute).
        var maintenance = formula
        var method = NutritionTarget.Method.formula
        let end = calendar.startOfDay(for: today)
        if let start = calendar.date(byAdding: .day, value: -adaptiveWindowDays, to: end) {
            let inWindow: (Date) -> Bool = { let d = calendar.startOfDay(for: $0); return d >= start && d < end }
            let threshold = formula * completeDayShare
            let intake = intakeByDay.filter { inWindow($0.key) && $0.value >= threshold }.map { $0.value }
            let windowWeights = weights.filter { inWindow($0.date) }
            if let observed = observedMaintenance(dailyIntake: intake, weights: windowWeights, calendar: calendar) {
                let bounded = min(max(observed, formula * (1 - adaptiveMaxDeviation)), formula * (1 + adaptiveMaxDeviation))
                maintenance = bounded
                method = .adaptive(days: intake.count)
                lines.append("Aus deinen Daten (\(intake.count) erfasste Tage, Gewichtstrend): \(GermanFormat.integer(Int(bounded.rounded()))) kcal Verbrauch"
                    + (bounded != observed ? " (auf ±30 % der Formel begrenzt)" : "") + " – ersetzt die Formel")
            } else {
                lines.append("Ab \(adaptiveMinimumDays) vollständig erfassten Tagen und \(adaptiveMinimumWeights) Wiegungen in 4 Wochen schätzt die App deinen Verbrauch aus Essen und Gewicht (bisher \(intake.count) Tage, \(windowWeights.count) Wiegungen).")
            }
        }

        // Tempo aus den Zielen, auf 0,5–1 % begrenzt; ohne Zieltermin 0,5 %.
        let range = WeightGoal.recommendedWeeklyLossPercent
        var percent = range.lowerBound
        if let pace = GoalCheck.weightPace(goals.weight, currentKg: currentWeightKg, today: today, calendar: calendar), pace.assessment != .invalid {
            percent = min(max(pace.percentPerWeek, range.lowerBound), range.upperBound)
        }
        let goalReached = currentWeightKg <= goals.weight.goalKg
        if goalReached { percent = 0 }
        let deficit = currentWeightKg * percent / 100 * kcalPerKg / 7
        // Nie unter den Grundumsatz.
        let kcal = max(maintenance - deficit, bmr)
        if goalReached {
            lines.append("Zielgewicht erreicht: kein Defizit, Ziel = Verbrauch")
        } else {
            lines.append("− \(GermanFormat.integer(Int(deficit.rounded()))) kcal Defizit für \(GermanFormat.decimal(percent, fractionDigits: 2)) % KG/Woche (7.700 kcal/kg; Korridor 0,5–1 %, Helms 2014)")
        }
        if kcal > maintenance - deficit { lines.append("Auf Grundumsatz angehoben – weniger wäre auf Dauer nicht sinnvoll") }

        let protein = currentWeightKg * profile.proteinPerKg
        lines.append("Eiweiß \(GermanFormat.decimal(profile.proteinPerKg)) g/kg × \(GermanFormat.decimal(currentWeightKg)) kg = \(Int(protein.rounded())) g (Morton 2018; im Defizit schützt es die Muskulatur, Helms 2014)")

        return NutritionTarget(kcal: kcal, proteinG: protein, maintenanceKcal: maintenance, bmrKcal: bmr,
                               deficitKcal: deficit, weeklyLossPercent: percent, method: method, explanation: lines)
    }
}
