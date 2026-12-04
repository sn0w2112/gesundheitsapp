import Foundation

/// HRV-Status, wie Garmin ihn über Nacht ermittelt.
public enum HRVStatus: String, Sendable, CaseIterable, Codable {
    case balanced, unbalanced, low, poor

    public var displayName: String {
        switch self {
        case .balanced: return "Ausgeglichen"
        case .unbalanced: return "Unausgeglichen"
        case .low: return "Niedrig"
        case .poor: return "Schlecht"
        }
    }
}

/// Tageswerte. `date` ist immer der Tagesbeginn (00:00 Uhr).
/// Schlaf und HRV gehören zu der Nacht, die an diesem Tag endet (Garmin-Konvention).
public struct DailyMetrics: Sendable, Equatable, Codable {
    public var date: Date
    public var sleepSeconds: Int?
    public var hrvOvernightMs: Double?
    public var hrvStatus: HRVStatus?
    public var restingHeartRate: Int?
    public var steps: Int?
    public var weightKg: Double?
    public var hydrationMl: Int?
    public var trainingReadiness: Int?
    public var stressAverage: Int?

    public init(
        date: Date,
        sleepSeconds: Int? = nil,
        hrvOvernightMs: Double? = nil,
        hrvStatus: HRVStatus? = nil,
        restingHeartRate: Int? = nil,
        steps: Int? = nil,
        weightKg: Double? = nil,
        hydrationMl: Int? = nil,
        trainingReadiness: Int? = nil,
        stressAverage: Int? = nil
    ) {
        self.date = date
        self.sleepSeconds = sleepSeconds
        self.hrvOvernightMs = hrvOvernightMs
        self.hrvStatus = hrvStatus
        self.restingHeartRate = restingHeartRate
        self.steps = steps
        self.weightKg = weightKg
        self.hydrationMl = hydrationMl
        self.trainingReadiness = trainingReadiness
        self.stressAverage = stressAverage
    }
}

public enum ActivityType: String, Sendable, CaseIterable, Codable {
    case indoorCycling, roadCycling, gravelCycling, commuteCycling
    case running, trackRunning, strength, core, swimming, other

    public var displayName: String {
        switch self {
        case .indoorCycling: return "Rollentrainer"
        case .roadCycling: return "Rennrad"
        case .gravelCycling: return "Gravel"
        case .commuteCycling: return "Pendeln (Rad)"
        case .running: return "Laufen"
        case .trackRunning: return "Tempolauf Bahn"
        case .strength: return "Kraft"
        case .core: return "Rumpf"
        case .swimming: return "Schwimmen"
        case .other: return "Sonstiges"
        }
    }
}

public struct Activity: Sendable, Equatable, Identifiable, Codable {
    public var id: String
    public var start: Date
    public var type: ActivityType
    public var durationMinutes: Int

    public init(id: String, start: Date, type: ActivityType, durationMinutes: Int) {
        self.id = id
        self.start = start
        self.type = type
        self.durationMinutes = durationMinutes
    }
}

/// Garmin-Belastungsfokus der letzten 4 Wochen mit Zielbereichen je Kategorie.
public struct LoadFocus: Sendable, Equatable, Codable {
    public enum Category: String, Sendable, CaseIterable, Codable {
        case lowAerobic, highAerobic, anaerobic

        public var displayName: String {
            switch self {
            case .lowAerobic: return "Niedrig aerob"
            case .highAerobic: return "Hoch aerob"
            case .anaerobic: return "Anaerob"
            }
        }
    }

    public struct Value: Sendable, Equatable, Codable {
        public var load: Double
        public var targetRange: ClosedRange<Double>

        public init(load: Double, targetRange: ClosedRange<Double>) {
            self.load = load
            self.targetRange = targetRange
        }
    }

    public var lowAerobic: Value
    public var highAerobic: Value
    public var anaerobic: Value

    public init(lowAerobic: Value, highAerobic: Value, anaerobic: Value) {
        self.lowAerobic = lowAerobic
        self.highAerobic = highAerobic
        self.anaerobic = anaerobic
    }

    public func value(for category: Category) -> Value {
        switch category {
        case .lowAerobic: return lowAerobic
        case .highAerobic: return highAerobic
        case .anaerobic: return anaerobic
        }
    }

    public var shortages: [Category] {
        Category.allCases.filter { value(for: $0).load < value(for: $0).targetRange.lowerBound }
    }

    public var excesses: [Category] {
        Category.allCases.filter { value(for: $0).load > value(for: $0).targetRange.upperBound }
    }
}

/// Zielwerte fürs Dashboard. Kommen aus den Zielen (`GoalSettings.targets`); `standard` gilt, solange keine eingerichtet sind.
public struct Targets: Sendable, Equatable, Codable {
    public var sleepHours: Double = 7.5
    public var dailySteps: Int = 8_000
    public var trainerSessionsPerWeek: Int = 2
    public var startWeightKg: Double = 95
    public var goalWeightKg: Double = 85
    public var hydrationMl: Int = 2_500
    /// Empfohlene Abnahme in % Körpergewicht pro Woche (Helms et al. 2014: 0,5–1 %).
    public var weeklyLossPercent: ClosedRange<Double> = 0.5...1.0
    /// Kacheln abgeschalteter Gewohnheiten.
    public var hiddenTiles: Set<TileKind> = []

    public init() {}

    public static let standard = Targets()
}

public extension Calendar {
    /// Gregorianischer Kalender mit Wochenbeginn Montag (ISO 8601) in der aktuellen Zeitzone.
    static var germanWeek: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        calendar.locale = Locale(identifier: "de_DE")
        calendar.timeZone = .current
        return calendar
    }
}
