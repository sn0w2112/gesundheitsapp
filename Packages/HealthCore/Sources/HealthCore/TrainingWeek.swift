import Foundation

public enum TrainingWeek {
    /// Anzahl Einheiten eines Typs in der Kalenderwoche (Mo–So), die `day` enthält.
    public static func sessions(
        of type: ActivityType,
        in activities: [Activity],
        weekContaining day: Date,
        calendar: Calendar
    ) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return 0 }
        return activities.filter { $0.type == type && $0.start >= week.start && $0.start < week.end }.count
    }

    /// Verbleibende Tage der Woche inklusive heute (Freitag → 3).
    public static func remainingDays(inWeekContaining day: Date, calendar: Calendar) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return 0 }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: week.end).day ?? 0
    }

    /// Bereits begonnene Tage der Woche inklusive heute (Freitag → 5).
    public static func elapsedDays(inWeekContaining day: Date, calendar: Calendar) -> Int {
        7 - remainingDays(inWeekContaining: day, calendar: calendar) + 1
    }
}

/// Stufen der Garmin-Trainingsbereitschaft (0–100).
public enum ReadinessLevel: Sendable, Equatable {
    case poor, low, moderate, high, prime

    public init(score: Int) {
        switch score {
        case ..<25: self = .poor
        case 25..<50: self = .low
        case 50..<75: self = .moderate
        case 75..<95: self = .high
        default: self = .prime
        }
    }

    public var displayName: String {
        switch self {
        case .poor: return "Schlecht"
        case .low: return "Niedrig"
        case .moderate: return "Mäßig"
        case .high: return "Hoch"
        case .prime: return "Optimal"
        }
    }
}
