import Foundation

/// Erzeugt plausible, reproduzierbare Testdaten für die letzten Wochen.
/// Wird ersetzt durch die Garmin-Anbindung (Bauplan Schritt 2), ohne dass sich das Dashboard ändert.
public struct TestDataSource: HealthDataSource {
    public let name = "Testdaten"
    public static let historyDays = 120

    private let metrics: [DailyMetrics]
    private let allActivities: [Activity]
    private let focus: LoadFocus

    public init(today: Date = Date(), calendar: Calendar = .germanWeek, seed: UInt64 = 42) {
        var rng = SeededGenerator(seed: seed)
        let lastDay = calendar.startOfDay(for: today)
        var metrics: [DailyMetrics] = []
        var activities: [Activity] = []

        for index in 0..<Self.historyDays {
            guard let day = calendar.date(byAdding: .day, value: index - (Self.historyDays - 1), to: lastDay) else { continue }
            // Alle Zufallswerte immer ziehen, damit die Reihenfolge stabil bleibt.
            let sleepHours = rng.next(in: 6.3...8.3)
            let hrv = rng.next(in: 40...56)
            let restingHR = rng.next(in: 49...55.9)
            let steps = rng.next(in: 4_500...12_500)
            let weightNoise = rng.next(in: -0.4...0.4)
            let hydration = rng.next(in: 1_600...3_000)
            let readiness = rng.next(in: 35...92)
            let stress = rng.next(in: 18...42)
            let skipTraining = rng.next(in: 0...1) < 0.15

            metrics.append(DailyMetrics(
                date: day,
                sleepSeconds: Int(sleepHours * 3600),
                hrvOvernightMs: hrv.rounded(),
                hrvStatus: hrv < 43 ? .unbalanced : .balanced,
                restingHeartRate: Int(restingHR),
                steps: Int(steps),
                // Abnahme von ca. 0,5 kg/Woche, heute ca. 91 kg; an jedem 6. Tag fehlt die Messung.
                weightKg: index % 6 == 4 ? nil : ((91.0 + Double(Self.historyDays - 1 - index) * 0.075 + weightNoise) * 10).rounded() / 10,
                hydrationMl: Int(hydration / 50) * 50,
                trainingReadiness: Int(readiness),
                stressAverage: Int(stress)
            ))

            let weekday = calendar.component(.weekday, from: day) // 1 = Sonntag … 7 = Samstag
            let plan: (ActivityType, Int, Int)? = {
                switch weekday {
                case 2: return (.strength, 30, 18)
                case 3: return skipTraining ? nil : (.indoorCycling, 60, 19)
                case 4: return (.commuteCycling, 35, 7)
                case 5: return (.running, 40, 18)
                case 7: return skipTraining ? nil : (.indoorCycling, 75, 9)
                case 1: return skipTraining ? nil : (.gravelCycling, 120, 10)
                default: return nil
                }
            }()
            if case let (type, minutes, hour)? = plan, let start = calendar.date(byAdding: .hour, value: hour, to: day), start <= today {
                activities.append(Activity(id: "test-\(index)-\(type.rawValue)", start: start, type: type, durationMinutes: minutes))
            }
        }

        self.metrics = metrics
        self.allActivities = activities
        self.focus = LoadFocus(
            lowAerobic: .init(load: 430, targetRange: 300...620),
            highAerobic: .init(load: 160, targetRange: 210...470),
            anaerobic: .init(load: 45, targetRange: 0...160)
        )
    }

    public func dailyMetrics(from start: Date, to end: Date) async throws -> [DailyMetrics] {
        metrics.filter { $0.date >= start && $0.date <= end }
    }

    public func activities(from start: Date, to end: Date) async throws -> [Activity] {
        allActivities.filter { $0.start >= start && $0.start <= end }
    }

    public func loadFocus(on day: Date) async throws -> LoadFocus? {
        focus
    }
}

/// Einfacher, reproduzierbarer Zufallsgenerator (SplitMix64).
struct SeededGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        let unit = Double(nextUInt64() >> 11) / Double(1 << 53)
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }
}
