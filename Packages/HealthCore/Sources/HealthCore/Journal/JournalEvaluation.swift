import Foundation

/// Persönliche Hooper-Basis: Mittelwert und Standardabweichung der Summe über die letzten Wochen.
public struct HooperBaseline: Sendable, Equatable {
    public var mean: Double
    public var standardDeviation: Double
    public var entries: Int

    /// Ab dieser Summe gilt der Tag als auffällig (Mittel + 1 SD, Konzept Steuerung).
    public var alertThreshold: Double { mean + standardDeviation }
}

/// Bewertung eines Morgen-Checks gegen die persönliche Basis.
public struct HooperAssessment: Sendable, Equatable {
    public var total: Int
    public var baseline: HooperBaseline?
    public var alertItems: [HooperScores.Item]

    /// Summe ≥ Mittel + 1 SD der eigenen Basis.
    public var totalElevated: Bool {
        guard let baseline else { return false }
        return Double(total) >= baseline.alertThreshold
    }

    /// Gelbes Signal für die Ampel in Schritt 4.
    public var isWarning: Bool { totalElevated || !alertItems.isEmpty }
}

public enum JournalEvaluation {
    /// Fenster für die persönliche Basis (Tage vor dem bewerteten Tag).
    public static let baselineWindowDays = 28
    /// Mindestanzahl Morgen-Checks, bevor die Basis gilt.
    public static let baselineMinimumEntries = 7

    /// Basis aus den Morgen-Checks der `windowDays` Tage **vor** `day` (der Tag selbst zählt nicht mit).
    public static func hooperBaseline(
        _ days: [JournalDay],
        before day: Date,
        calendar: Calendar,
        windowDays: Int = baselineWindowDays,
        minimumEntries: Int = baselineMinimumEntries
    ) -> HooperBaseline? {
        let end = calendar.startOfDay(for: day)
        guard let start = calendar.date(byAdding: .day, value: -windowDays, to: end) else { return nil }
        var perDay: [Date: Int] = [:]
        for entry in days {
            let entryDay = calendar.startOfDay(for: entry.date)
            guard entryDay >= start, entryDay < end, let hooper = entry.hooper else { continue }
            perDay[entryDay] = hooper.total
        }
        let values = perDay.values.map(Double.init)
        guard values.count >= max(minimumEntries, 2), let mean = Statistics.mean(values) else { return nil }
        // Stichproben-Standardabweichung (n − 1).
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        return HooperBaseline(mean: mean, standardDeviation: variance.squareRoot(), entries: values.count)
    }

    /// Bewertet den Morgen-Check des Tages `day`. `nil`, wenn an dem Tag kein Check vorliegt.
    public static func assessHooper(_ days: [JournalDay], on day: Date, calendar: Calendar) -> HooperAssessment? {
        let target = calendar.startOfDay(for: day)
        guard let hooper = days.first(where: { calendar.startOfDay(for: $0.date) == target })?.hooper else { return nil }
        return HooperAssessment(
            total: hooper.total,
            baseline: hooperBaseline(days, before: target, calendar: calendar),
            alertItems: hooper.alertItems
        )
    }

    /// Aktivitäten im Zeitraum, für die noch keine Session-RPE erfasst ist (neueste zuerst).
    public static func unratedActivities(
        _ activities: [Activity],
        ratings: [SessionRating],
        since start: Date,
        until end: Date = .distantFuture
    ) -> [Activity] {
        let rated = Set(ratings.map(\.id))
        return activities
            .filter { $0.start >= start && $0.start <= end && !rated.contains($0.id) }
            .sorted { $0.start > $1.start }
    }

    /// Summe der Session-Last (sRPE × min) je Kalendertag. Grundlage für Fitness/Ermüdung in Schritt 4.
    public static func dailyLoad(_ ratings: [SessionRating], calendar: Calendar) -> [Date: Int] {
        var result: [Date: Int] = [:]
        for rating in ratings {
            result[calendar.startOfDay(for: rating.start), default: 0] += rating.load
        }
        return result
    }
}
