import Foundation

public struct DashboardInput: Sendable {
    public var today: Date
    public var days: [DailyMetrics]
    public var activities: [Activity]
    public var loadFocus: LoadFocus?
    /// Tage (Tagesbeginn), an denen „Kein Saft“ abgehakt wurde.
    public var noJuiceDays: Set<Date>
    /// Journal (Hooper, Krankheit, Alkohol) für die Tagesampel.
    public var journal: [JournalDay]
    /// Session-RPE aller bewerteten Einheiten für Belastung und Belastungsfokus.
    public var ratings: [SessionRating]
    public var targets: Targets
    public var calendar: Calendar

    public init(
        today: Date,
        days: [DailyMetrics],
        activities: [Activity],
        loadFocus: LoadFocus?,
        noJuiceDays: Set<Date> = [],
        journal: [JournalDay] = [],
        ratings: [SessionRating] = [],
        targets: Targets = .standard,
        calendar: Calendar = .germanWeek
    ) {
        self.today = today
        self.days = days
        self.activities = activities
        self.loadFocus = loadFocus
        self.noJuiceDays = noJuiceDays
        self.journal = journal
        self.ratings = ratings
        self.targets = targets
        self.calendar = calendar
    }
}

/// Baut aus Rohdaten die Dashboard-Kacheln. Reine Funktion, unabhängig von der Datenquelle.
public enum DashboardBuilder {
    /// Wie viele Tage Daten das Dashboard braucht: HRV-Normalband 60 Tage + 7-Tage-Mittel,
    /// Fitness (42-Tage-Mittel) läuft ohnehin aus der lokal gespeicherten Session-RPE.
    public static let requiredHistoryDays = 90

    public static func build(_ input: DashboardInput) -> [DashboardTile] {
        let context = Context(input)
        return [
            readiness(context), sleep(context), hrv(context), restingHeartRate(context), steps(context), trainer(context),
            weight(context), hydration(context), noJuice(context), trainingLoad(context), loadFocus(context)
        ].filter { !input.targets.hiddenTiles.contains($0.id) }
    }

    // MARK: - Kontext

    struct Context {
        let input: DashboardInput
        let calendar: Calendar
        let today: Date
        let targets: Targets
        let todayMetrics: DailyMetrics?
        /// Alle Tageswerte nach Tagesbeginn.
        let byDay: [Date: DailyMetrics]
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
            self.byDay = byDay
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

    /// Basis = Mittel der 30 Vortage (wie in der Tagesampel). Solange dafür zu wenige Werte vorliegen,
    /// gilt ersatzweise der 7-Tage-Schnitt. ≥ +5 Schläge zählen in der Ampel als gelbes Signal.
    static func restingHeartRate(_ c: Context) -> DashboardTile {
        let current = c.todayMetrics?.restingHeartRate
        let values30 = (1...DailyReadiness.restingBaselineDays).compactMap { offset in
            c.calendar.date(byAdding: .day, value: -offset, to: c.today).flatMap { c.byDay[$0]?.restingHeartRate.map(Double.init) }
        }
        let uses30 = values30.count >= DailyReadiness.restingBaselineMinimumValues
        let baseline = uses30 ? Statistics.mean(values30) : Statistics.mean(c.previous7.compactMap { $0.restingHeartRate.map(Double.init) })
        var detail = "Basis \(uses30 ? "30" : "7") Tage \(baseline.map { "\(Int($0.rounded())) bpm" } ?? "–")"
        var status = TileStatus.neutral
        if let current, let baseline {
            let delta = current - Int(baseline.rounded())
            detail += " · \(GermanFormat.signedInteger(delta))"
            status = delta >= DailyReadiness.restingWarningDelta ? .alert : (delta >= 3 ? .caution : .good)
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
        let assessment = DailyReadiness.assess(ReadinessInput(
            today: c.today, days: c.input.days, journal: c.input.journal,
            ratings: c.input.ratings, activities: c.input.activities, calendar: c.calendar
        ))
        let status: TileStatus
        switch assessment.color {
        case .green: status = .good
        case .yellowGreen: status = .mild
        case .yellow: status = .caution
        case .red: status = .alert
        case .unknown: status = .neutral
        }
        var notes = assessment.notes
        if let score = c.todayMetrics?.trainingReadiness {
            notes.append("Garmin-Trainingsbereitschaft zum Vergleich: \(score) (\(ReadinessLevel(score: score).displayName)). Formel nicht offengelegt, steuert nicht.")
        }
        let lines = assessment.signals.map { signal in
            TileExplanation.Line(
                title: signal.kind.displayName, value: signal.value, text: signal.explanation,
                status: signal.level.tileStatus, source: signal.kind.source
            )
        }
        let rule = "Krankheit unter dem Hals → Rot. HRV-Trend unter dem Band und Ruhepuls ≥ +5 → Rot. Sonst: 0 gelbe Signale = Grün, 1 = Gelb-Grün, ≥ 2 = Gelb."
        return DashboardTile(
            id: .readiness, title: "Tagesampel", symbol: "light.beacon.max.fill",
            value: assessment.color.displayName,
            detail: "\(assessment.color.advice)\n\(assessment.trigger)",
            status: status,
            explanation: TileExplanation(summary: rule, lines: lines, notes: notes)
        )
    }

    static func trainingLoad(_ c: Context) -> DashboardTile {
        let title = "Belastung (Form)"
        let symbol = "chart.line.uptrend.xyaxis"
        let summary = "Last je Einheit = Session-RPE × Minuten (Foster et al. 2001). Fitness = 42-Tage-Mittel, Ermüdung = 7-Tage-Mittel der Tageslast, Form = Fitness − Ermüdung (Banister 1975, TrainingPeaks PMC). Das Acute:Chronic-Verhältnis wird bewusst nicht als Regel genutzt (Impellizzeri et al. 2020)."
        guard let load = TrainingLoad.status(c.input.ratings, on: c.today, calendar: c.calendar) else {
            return DashboardTile(id: .trainingLoad, title: title, symbol: symbol, value: "–",
                                 detail: "Noch keine Einheit mit Session-RPE · im Journal bewerten",
                                 status: .neutral, explanation: TileExplanation(summary: summary))
        }
        let status: TileStatus = load.isWarmingUp ? .neutral : (load.isFatigueHigh ? .caution : .good)
        var detail = "Fitness \(Int(load.fitness.rounded())) · Ermüdung \(Int(load.fatigue.rounded())) · 7 Tage \(GermanFormat.integer(load.last7DaysLoad)) AU"
        if load.isWarmingUp {
            detail += "\nAnlaufphase: \(load.daysOfData) von \(TrainingLoad.minimumDays) Tagen"
        } else if load.isFatigueHigh {
            detail += "\nErmüdung > 30 % über Fitness"
        }
        let weekStart = c.calendar.date(byAdding: .day, value: -6, to: c.today) ?? c.today
        let unrated = JournalEvaluation.unratedActivities(c.input.activities, ratings: c.input.ratings, since: weekStart, until: c.input.today)
        var notes: [String] = []
        if !unrated.isEmpty {
            notes.append("\(unrated.count) \(unrated.count == 1 ? "Einheit" : "Einheiten") der letzten 7 Tage ohne Session-RPE: fehlen in der Last.")
        }
        notes.append("Last heute bisher: \(GermanFormat.integer(load.todayLoad)) AU. Fitness und Ermüdung zeigen den Stand von gestern Abend.")
        return DashboardTile(
            id: .trainingLoad, title: title, symbol: symbol,
            value: "Form \(GermanFormat.signedInteger(Int(load.form.rounded())))",
            detail: detail, status: status,
            explanation: TileExplanation(summary: summary, notes: notes)
        )
    }

    static func loadFocus(_ c: Context) -> DashboardTile {
        let title = "Belastungsfokus (4 Wochen)"
        let symbol = "chart.bar.fill"
        let distribution = IntensityDistribution.compute(ratings: c.input.ratings, activities: c.input.activities, on: c.today, calendar: c.calendar)
        let summary = "Ausdauerminuten (Rad, Laufen, Schwimmen) der letzten 28 Tage nach Session-RPE: 1–4 locker, 5–6 mittel, 7–10 hart (Seiler & Kjerland 2006). Ziel: mindestens 75 % locker (Seiler 2010, ca. 80/20)."
        var notes: [String] = []
        if distribution.unratedSessions > 0 {
            notes.append("\(distribution.unratedSessions) Ausdauer-\(distribution.unratedSessions == 1 ? "Einheit" : "Einheiten") ohne Session-RPE fehlen.")
        }
        if let focus = c.input.loadFocus {
            let garmin = LoadFocus.Category.allCases.map { "\($0.displayName) \(Int(focus.value(for: $0).load.rounded()))" }.joined(separator: " · ")
            notes.append("Garmin zum Vergleich: \(garmin).")
        }
        guard distribution.hasEnoughData else {
            return DashboardTile(id: .loadFocus, title: title, symbol: symbol, value: "–",
                                 detail: "Ab \(IntensityDistribution.minimumSessions) bewerteten Ausdauer-Einheiten (bisher \(distribution.sessions))",
                                 status: .neutral, explanation: TileExplanation(summary: summary, notes: notes))
        }
        let easy = distribution.share(.easy)
        let percent = { (share: Double) in "\(Int((share * 100).rounded())) %" }
        let detail = IntensityDistribution.Zone.allCases
            .map { "\($0.displayName) \(percent(distribution.share($0)))" }
            .joined(separator: " · ") + "\n\(GermanFormat.integer(distribution.totalMinutes)) min in \(distribution.sessions) Einheiten"
        return DashboardTile(
            id: .loadFocus, title: title, symbol: symbol,
            value: distribution.meetsTarget ? "Ausgewogen" : "Zu viel Intensität",
            detail: detail,
            progress: min(easy / IntensityDistribution.easyShareTarget, 1),
            status: distribution.meetsTarget ? .good : .caution,
            explanation: TileExplanation(summary: summary, notes: notes)
        )
    }
}

extension ReadinessSignal.Level {
    var tileStatus: TileStatus {
        switch self {
        case .unavailable: return .neutral
        case .ok: return .good
        case .warning: return .caution
        case .critical: return .alert
        }
    }
}
