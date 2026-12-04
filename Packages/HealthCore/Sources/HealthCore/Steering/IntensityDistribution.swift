import Foundation

/// Eigener Belastungsfokus: Verteilung der Ausdauerminuten auf locker / mittel / hart.
///
/// Die Personal API liefert keine Pulszonen je Einheit, deshalb ordnet die App jede Einheit über ihre
/// Session-RPE einer der drei Zonen zu (Seiler & Kjerland 2006: RPE 1–4 locker, 5–6 Schwelle, 7–10 hart).
/// Ziel im Gesundheitsmodus: mindestens 75 % der Ausdauerzeit locker (Seiler 2010, ca. 80/20).
public struct IntensityDistribution: Sendable, Equatable {
    public enum Zone: String, Sendable, CaseIterable {
        case easy, moderate, hard

        public var displayName: String {
            switch self {
            case .easy: return "Locker"
            case .moderate: return "Mittel"
            case .hard: return "Hart"
            }
        }

        public init(rpe: Int) {
            switch rpe {
            case ...4: self = .easy
            case 5...6: self = .moderate
            default: self = .hard
            }
        }
    }

    public static let windowDays = 28
    /// Ziel: Anteil lockerer Ausdauerminuten.
    public static let easyShareTarget = 0.75
    /// Erst ab so vielen bewerteten Ausdauer-Einheiten im Fenster wird bewertet.
    public static let minimumSessions = 3

    public var minutes: [Zone: Int]
    public var sessions: Int
    /// Ausdauer-Einheiten im Fenster ohne Session-RPE (fehlen in der Verteilung).
    public var unratedSessions: Int

    public var totalMinutes: Int { minutes.values.reduce(0, +) }

    public func share(_ zone: Zone) -> Double {
        totalMinutes > 0 ? Double(minutes[zone] ?? 0) / Double(totalMinutes) : 0
    }

    public var hasEnoughData: Bool { sessions >= Self.minimumSessions && totalMinutes > 0 }
    public var meetsTarget: Bool { share(.easy) >= Self.easyShareTarget }

    public static func isEndurance(_ type: ActivityType) -> Bool {
        switch type {
        case .indoorCycling, .roadCycling, .gravelCycling, .commuteCycling, .running, .trackRunning, .swimming: return true
        case .strength, .core, .other: return false
        }
    }

    /// Verteilung der letzten `windowDays` Tage bis einschließlich `today`.
    public static func compute(
        ratings: [SessionRating],
        activities: [Activity],
        on today: Date,
        calendar: Calendar,
        windowDays: Int = windowDays
    ) -> IntensityDistribution {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let start = calendar.date(byAdding: .day, value: -windowDays, to: end) ?? end
        var minutes: [Zone: Int] = [:]
        var sessions = 0
        let rated = ratings.filter { $0.start >= start && $0.start < end && isEndurance($0.type) }
        for rating in rated {
            minutes[Zone(rpe: rating.rpe), default: 0] += rating.durationMinutes
            sessions += 1
        }
        let ratedIds = Set(ratings.map(\.id))
        let unrated = activities.filter { $0.start >= start && $0.start < end && isEndurance($0.type) && !ratedIds.contains($0.id) }.count
        return IntensityDistribution(minutes: minutes, sessions: sessions, unratedSessions: unrated)
    }
}
