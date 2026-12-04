import Foundation

/// Baut die Ernährungs-Kachel aus Zielen, Tagebuch und Garmin-Gewichten.
public enum NutritionDashboard {
    /// Tagesziel für `day`, berechnet mit dem Stand bis zum Vortag.
    public static func target(goals: GoalSettings, profile: NutritionProfile, items: [FoodLogItem], days: [DailyMetrics],
                              on day: Date, calendar: Calendar = .germanWeek) -> NutritionTarget {
        let weights = days.compactMap { d in d.weightKg.map { DatedValue(date: d.date, value: $0) } }
        let current = Statistics.windowMean(weights, endingOn: day, calendar: calendar, minimumDays: 1)
            ?? weights.filter { $0.date <= day }.max { $0.date < $1.date }?.value
            ?? goals.weight.startKg
        return EnergyBalance.target(goals: goals, profile: profile, currentWeightKg: current,
                                    intakeByDay: intakeByDay(items, calendar: calendar), weights: weights,
                                    today: day, calendar: calendar)
    }

    public static func intakeByDay(_ items: [FoodLogItem], calendar: Calendar) -> [Date: Double] {
        var result: [Date: Double] = [:]
        for item in items { result[calendar.startOfDay(for: item.day), default: 0] += item.nutrients.kcal }
        return result
    }

    /// Ergebnis je Tag für die letzten `count` abgeschlossenen Tage (ohne heute), jüngster zuerst.
    public static func pastResults(goals: GoalSettings, profile: NutritionProfile, items: [FoodLogItem], days: [DailyMetrics],
                                   today: Date, count: Int = 7, calendar: Calendar = .germanWeek) -> [NutritionEvaluation.DayResult] {
        let start = calendar.startOfDay(for: today)
        return (1...max(count, 1)).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: start) else { return nil }
            let dayItems = items.filter { calendar.isDate($0.day, inSameDayAs: day) }
            let target = target(goals: goals, profile: profile, items: items, days: days, on: day, calendar: calendar)
            return NutritionEvaluation.evaluate(items: dayItems, target: target, isComplete: true)
        }
    }

    /// Kachel. Ohne Körperdaten ein Hinweis, sie im Reiter „Ernährung“ einzutragen.
    public static func tile(goals: GoalSettings?, items: [FoodLogItem], days: [DailyMetrics], now: Date, calendar: Calendar = .germanWeek) -> DashboardTile {
        guard let goals, let profile = goals.nutrition else {
            return DashboardTile(id: .nutrition, title: "Ernährung", symbol: "fork.knife", value: "–",
                                 detail: "Körperdaten im Reiter „Ernährung“ eintragen, dann rechnet die App dein Tagesziel aus.",
                                 status: .neutral)
        }
        let today = calendar.startOfDay(for: now)
        let todayItems = items.filter { calendar.isDate($0.day, inSameDayAs: today) }
        let target = target(goals: goals, profile: profile, items: items, days: days, on: today, calendar: calendar)
        let result = NutritionEvaluation.evaluate(items: todayItems, target: target, isComplete: false)
        let past = pastResults(goals: goals, profile: profile, items: items, days: days, today: today, calendar: calendar)
        return NutritionEvaluation.tile(today: result, lastDays: past)
    }
}

public extension Array where Element == FoodLogItem {
    /// Ø je erfasstem Tag für bestimmte Mahlzeiten in den `days` Tagen vor `day` (ohne `day`).
    /// Gezählt werden nur Tage mit mindestens einem Eintrag (egal welcher Mahlzeit), damit Tage ohne Erfassung
    /// den Schnitt nicht drücken. Für das Budget Mittag+Abend im Wochenplan (Schritt 7).
    func averagePerLoggedDay(meals: Set<Meal>, days: Int = 14, before day: Date, calendar: Calendar = .germanWeek) -> (average: Nutrients, loggedDays: Int) {
        let end = calendar.startOfDay(for: day)
        guard let start = calendar.date(byAdding: .day, value: -days, to: end) else { return (.zero, 0) }
        let window = filter { let d = calendar.startOfDay(for: $0.day); return d >= start && d < end }
        let loggedDays = Set(window.map { calendar.startOfDay(for: $0.day) }).count
        guard loggedDays > 0 else { return (.zero, 0) }
        let total = window.filter { meals.contains($0.meal) }.totalNutrients
        return (total.multiplied(by: 1 / Double(loggedDays)), loggedDays)
    }
}
