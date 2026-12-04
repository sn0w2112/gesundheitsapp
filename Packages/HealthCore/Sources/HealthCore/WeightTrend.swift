import Foundation

public enum WeightRateEvaluation: Sendable, Equatable {
    case onTrack, tooFast, tooSlow, notLosing, goalReached, insufficientData
}

/// Gewichtsverlauf auf Basis von 7-Tage-Schnitten (glättet Wasser- und Tagesschwankungen).
public struct WeightTrend: Sendable, Equatable {
    /// 7-Tage-Schnitt bis heute.
    public var currentAverage: Double
    /// 7-Tage-Schnitt der Woche davor (Tag −13 bis −7), falls genug Messungen.
    public var previousAverage: Double?
    public var goalKg: Double

    public init(currentAverage: Double, previousAverage: Double?, goalKg: Double) {
        self.currentAverage = currentAverage
        self.previousAverage = previousAverage
        self.goalKg = goalKg
    }

    public var weeklyChangeKg: Double? {
        previousAverage.map { currentAverage - $0 }
    }

    public var weeklyChangePercent: Double? {
        previousAverage.map { ($0 == 0) ? 0 : (currentAverage - $0) / $0 * 100 }
    }

    public var remainingKg: Double { currentAverage - goalKg }

    /// Wochen bis zum Ziel beim aktuellen Tempo (nur wenn abgenommen wird).
    public var weeksToGoal: Double? {
        guard remainingKg > 0, let change = weeklyChangeKg, change < 0 else { return nil }
        return remainingKg / -change
    }

    /// Bewertung gegen den empfohlenen Korridor (Standard 0,5–1 % pro Woche, Helms et al. 2014).
    public func evaluation(lossPercentRange: ClosedRange<Double> = Targets.standard.weeklyLossPercent) -> WeightRateEvaluation {
        if remainingKg <= 0 { return .goalReached }
        guard let percent = weeklyChangePercent else { return .insufficientData }
        let loss = -percent
        if loss > lossPercentRange.upperBound { return .tooFast }
        if loss >= lossPercentRange.lowerBound { return .onTrack }
        if loss > 0 { return .tooSlow }
        return .notLosing
    }
}

public enum WeightAnalysis {
    /// Mindestanzahl Tage mit Messung je 7-Tage-Fenster.
    public static let minimumDaysPerWindow = 3

    public static func trend(
        samples: [DatedValue],
        on day: Date,
        goalKg: Double,
        calendar: Calendar
    ) -> WeightTrend? {
        guard let current = Statistics.windowMean(samples, endingOn: day, calendar: calendar, minimumDays: minimumDaysPerWindow) else {
            return nil
        }
        let previousEnd = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: day))
        let previous = previousEnd.flatMap {
            Statistics.windowMean(samples, endingOn: $0, calendar: calendar, minimumDays: minimumDaysPerWindow)
        }
        return WeightTrend(currentAverage: current, previousAverage: previous, goalKg: goalKg)
    }
}
