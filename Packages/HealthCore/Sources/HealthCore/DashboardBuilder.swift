import Foundation

public struct DashboardInput: Sendable {
    public var today: Date
    public var days: [DailyMetrics]
    public var activities: [Activity]
    public var loadFocus: LoadFocus?
    /// Tage (Tagesbeginn), an denen „Kein Saft“ abgehakt wurde.
    public var noJuiceDays: Set<Date>
    public var targets: Targets
    public var calendar: Calendar

    public init(
        today: Date,
        days: [DailyMetrics],
        activities: [Activity],
        loadFocus: LoadFocus?,
        noJuiceDays: Set<Date> = [],
        targets: Targets = .standard,
        calendar: Calendar = .germanWeek
    ) {
        self.today = today
        self.days = days
        self.activities = activities
        self.loadFocus = loadFocus
        self.noJuiceDays = noJuiceDays
        self.targets = targets
        self.calendar = calendar
    }
}

/// Baut aus Rohdaten die Dashboard-Kacheln. Reine Funktion, unabhängig von der Datenquelle.
public enum DashboardBuilder {
    /// Wie viele Tage Daten das Dashboard braucht (Gewicht: zwei 7-Tage-Fenster).
    public static let requiredHistoryDays = 14

    public static func build(_ input: DashboardInput) -> [DashboardTile] {
        let context = Context(input)
        return [
            sleep(context), hrv(context), restingHeartRate(context), steps(context), trainer(context),
            weight(context), hydration(context), noJuice(context), readiness(context), loadFocus(context)
        ]
    }

    // MARK: - Kontext

    struct Context {
        let input: DashboardInput
        let calendar: Calendar
        let today: Date
        let targets: Targets
        let todayMetrics: DailyMetrics?
        /// Heute und die 6 Tage davor.
        let last7: [DailyMetrics]
        /// Die 7 Tage vor heute (ohne heute), z. B. als Basiswert.
        let previous7: [DailyMetrics]

        init(_ input: DashboardInput) {
            self.input = input
            calendar = input.calendar
            targets = input.targets
            let cal = input.calendar
            let today = cal.startOfDay(for: input.today)
            self.today = today
            let byDay = Dictionary(input.days.map { (cal.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { _, latest in latest })
            func days(_ offsets: ClosedRange<Int>) -> [DailyMetrics] {
                offsets.compactMap { cal.date(byAdding: .day, value: -$0, to: today).flatMap { byDay[$0] } }
            }
            todayMetrics = byDay[today]
            last7 = days(0...6)
            previous7 = days(1...7)
        }
    }

    // MARK: - Kacheln

    static func sleep(_ c: Context) -> DashboardTile {
        let target = Int(c.targets.sleepHours * 3600)
        let average = Statistics.mean(c.last7.compactMap { $0.sleepSeconds.map(Double.init) })
        let status: TileStatus
        if let average {
            if average >= Double(target) { status = .good }
            else if average >= Double(target - 30 * 60) { status = .caution }
            else { status = .alert }
        } else {
            status = .neutral
        }
        return DashboardTile(
            id: .sleep, title: "Schlaf", symbol: "bed.double.fill",
            value: c.todayMetrics?.sleepSeconds.map { GermanFormat.hoursMinutes(seconds: $0) } ?? "–",
            detail: "Ø 7 Tage \(average.map { GermanFormat.hoursMinutes(seconds: Int($0)) } ?? "–") · Ziel Ø \(GermanFormat.hoursMinutes(seconds: target))",
            progress: average.map { min($0 / Double(target), 1) },
            status: status
        )
    }

    static func hrv(_ c: Context) -> DashboardTile {
        let hrvStatus = c.todayMetrics?.hrvStatus
        let lastNight = c.todayMetrics?.hrvOvernightMs
        let average = Statistics.mean(c.last7.compactMap(\.hrvOvernightMs))
        let status: TileStatus
        switch hrvStatus {
        case .balanced: status = .good
        case .unbalanced: status = .caution
        case .low, .poor: status = .alert
        case nil: status = .neutral
        }
        return DashboardTile(
            id: .hrv, title: "HRV-Status", symbol: "waveform.path.ecg",
            value: hrvStatus?.displayName ?? "–",
            detail: "Letzte Nacht \(lastNight.map { "\(Int($0.rounded())) ms" } ?? "–") · Ø 7 Tage \(average.map { "\(Int($0.rounded())) ms" } ?? "–")",
            status: status
        )
    }

    /// Faustregel bis zur eigenen Ampel (Modul 4): ≥ 5 Schläge über dem 7-Tage-Basiswert ist auffällig.
    static func restingHeartRate(_ c: Context) -> DashboardTile {
        let current = c.todayMetrics?.restingHeartRate
        let baseline = Statistics.mean(c.previous7.compactMap { $0.restingHeartRate.map(Double.init) })
        var detail = "Basis 7 Tage \(baseline.map { "\(Int($0.rounded())) bpm" } ?? "–")"
        var status = TileStatus.neutral
        if let current, let baseline {
            let delta = current - Int(baseline.rounded())
            detail += " · \(GermanFormat.signedInteger(delta))"
            status = delta >= 5 ? .alert : (delta >= 3 ? .caution : .good)
        }
        return DashboardTile(
            id: .restingHeartRate, title: "Ruhepuls", symbol: "heart.fill",
            value: current.map { "\($0) bpm" } ?? "–", detail: detail, status: status
        )
    }

    static func steps(_ c: Context) -> DashboardTile {
        let target = c.targets.dailySteps
        let today = c.todayMetrics?.steps
        let average = Statistics.mean(c.last7.compactMap { $0.steps.map(Double.init) })
        let status: TileStatus
        if let average {
            if average >= Double(target) { status = .good }
            else if average >= Double(target) * 0.8 { status = .caution }
            else { status = .alert }
        } else {
            status = .neutral
        }
        return DashboardTile(
            id: .steps, title: "Schritte", symbol: "figure.walk",
            value: today.map(GermanFormat.integer) ?? "–",
            detail: "Ø 7 Tage \(average.map { GermanFormat.integer(Int($0.rounded())) } ?? "–") · Ziel Ø \(GermanFormat.integer(target))",
            progress: today.map { min(Double($0) / Double(target), 1) },
            status: status
        )
    }

    static func trainer(_ c: Context) -> DashboardTile {
        let target = c.targets.trainerSessionsPerWeek
        let count = TrainingWeek.sessions(of: .indoorCycling, in: c.input.activities, weekContaining: c.today, calendar: c.calendar)
        let remainingDays = TrainingWeek.remainingDays(inWeekContaining: c.today, calendar: c.calendar)
        let missing = max(target - count, 0)
        let status: TileStatus
        let detail: String
        if missing == 0 {
            status = .good
            detail = "Wochenziel erreicht"
        } else {
            status = missing > remainingDays ? .alert : (missing == remainingDays ? .caution : .neutral)
            detail = "Noch \(missing) offen · \(remainingDays) \(remainingDays == 1 ? "Tag" : "Tage") übrig (Mo–So)"
        }
        return DashboardTile(
            id: .trainer, title: "Rollentrainer", symbol: "bicycle",
            value: "\(count) / \(target)", detail: detail,
            progress: target > 0 ? min(Double(count) / Double(target), 1) : nil,
            status: status
        )
    }

    static func weight(_ c: Context) -> DashboardTile {
        let samples = c.input.days.compactMap { day in day.weightKg.map { DatedValue(date: day.date, value: $0) } }
        let goal = c.targets.goalWeightKg
        guard let trend = WeightAnalysis.trend(samples: samples, on: c.today, goalKg: goal, calendar: c.calendar) else {
            return DashboardTile(
                id: .weight, title: "Gewicht (Ø 7 Tage)", symbol: "scalemass.fill", value: "–",
                detail: "Zu wenig Messungen (mind. \(WeightAnalysis.minimumDaysPerWindow) in 7 Tagen)", status: .neutral
            )
        }

        var parts: [String] = []
        if let kg = trend.weeklyChangeKg, let percent = trend.weeklyChangePercent {
            parts.append("\(GermanFormat.signedDecimal(kg)) kg/Woche (\(GermanFormat.signedDecimal(percent)) %)")
        } else {
            parts.append("Trend ab nächster Woche")
        }
        parts.append(trend.remainingKg > 0
            ? "noch \(GermanFormat.decimal(trend.remainingKg)) kg bis \(GermanFormat.decimal(goal, fractionDigits: 0)) kg"
            : "Ziel \(GermanFormat.decimal(goal, fractionDigits: 0)) kg erreicht")

        let status: TileStatus
        switch trend.evaluation(lossPercentRange: c.targets.weeklyLossPercent) {
        case .onTrack, .goalReached: status = .good
        case .tooSlow, .tooFast: status = .caution
        case .notLosing: status = .alert
        case .insufficientData: status = .neutral
        }

        let span = c.targets.startWeightKg - goal
        let progress = span > 0 ? min(max((c.targets.startWeightKg - trend.currentAverage) / span, 0), 1) : nil

        return DashboardTile(
            id: .weight, title: "Gewicht (Ø 7 Tage)", symbol: "scalemass.fill",
            value: "\(GermanFormat.decimal(trend.currentAverage)) kg",
            detail: parts.joined(separator: " · "),
            progress: progress, status: status
        )
    }

    static func hydration(_ c: Context) -> DashboardTile {
        let target = c.targets.hydrationMl
        let today = c.todayMetrics?.hydrationMl
        return DashboardTile(
            id: .hydration, title: "Trinkmenge", symbol: "drop.fill",
            value: today.map { GermanFormat.liters(milliliters: $0) } ?? "–",
            detail: "Ziel \(GermanFormat.liters(milliliters: target))",
            progress: today.map { min(Double($0) / Double(target), 1) },
            status: (today ?? 0) >= target ? .good : .neutral
        )
    }

    static func noJuice(_ c: Context) -> DashboardTile {
        let marked = Set(c.input.noJuiceDays.map { c.calendar.startOfDay(for: $0) })
        let doneToday = marked.contains(c.today)
        let elapsed = TrainingWeek.elapsedDays(inWeekContaining: c.today, calendar: c.calendar)
        let doneThisWeek = (0..<elapsed).filter { offset in
            c.calendar.date(byAdding: .day, value: -offset, to: c.today).map(marked.contains) ?? false
        }.count
        return DashboardTile(
            id: .noJuice, title: "Kein Saft", symbol: "checkmark.seal.fill",
            value: doneToday ? "Geschafft" : "Offen",
            detail: "Diese Woche \(doneThisWeek) von \(elapsed) \(elapsed == 1 ? "Tag" : "Tagen")",
            progress: Double(doneThisWeek) / Double(max(elapsed, 1)),
            status: doneToday ? .good : .neutral
        )
    }

    static func readiness(_ c: Context) -> DashboardTile {
        guard let score = c.todayMetrics?.trainingReadiness else {
            return DashboardTile(id: .readiness, title: "Trainingsbereitschaft", symbol: "gauge.with.dots.needle.67percent",
                                 value: "–", detail: "Garmin gibt den Wert nicht frei · eigene Berechnung folgt (Schritt 4)", status: .neutral)
        }
        let level = ReadinessLevel(score: score)
        let status: TileStatus
        switch level {
        case .high, .prime: status = .good
        case .moderate: status = .neutral
        case .low: status = .caution
        case .poor: status = .alert
        }
        return DashboardTile(
            id: .readiness, title: "Trainingsbereitschaft", symbol: "gauge.with.dots.needle.67percent",
            value: "\(score)", detail: "\(level.displayName) · Garmin-Wert, nur zum Vergleich",
            progress: Double(min(max(score, 0), 100)) / 100, status: status
        )
    }

    static func loadFocus(_ c: Context) -> DashboardTile {
        guard let focus = c.input.loadFocus else {
            return DashboardTile(id: .loadFocus, title: "Belastungsfokus (4 Wochen)", symbol: "chart.bar.fill",
                                 value: "–", detail: "Garmin gibt den Wert nicht frei · eigene Berechnung folgt (Schritt 4)", status: .neutral)
        }
        let value: String
        let status: TileStatus
        if let shortage = focus.shortages.first {
            value = "Mangel: \(shortage.displayName)"
            status = .caution
        } else if let excess = focus.excesses.first {
            value = "Zu viel: \(excess.displayName)"
            status = .caution
        } else {
            value = "Ausgewogen"
            status = .good
        }
        let detail = LoadFocus.Category.allCases
            .map { "\($0.displayName) \(Int(focus.value(for: $0).load.rounded()))" }
            .joined(separator: " · ")
        return DashboardTile(id: .loadFocus, title: "Belastungsfokus (4 Wochen)", symbol: "chart.bar.fill",
                             value: value, detail: detail, status: status)
    }
}
