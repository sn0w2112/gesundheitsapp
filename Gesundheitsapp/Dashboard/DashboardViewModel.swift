import Foundation
import Observation
import HealthCore

@MainActor
@Observable
final class DashboardViewModel {
    private(set) var tiles: [DashboardTile] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var lastUpdated: Date?
    /// Hinweise der Quelle zum letzten Abruf (z. B. ein einzelner Garmin-Endpunkt ohne Daten).
    private(set) var notes: [String] = []

    let calendar: Calendar = .germanWeek
    var sourceName: String { source.name }

    private var source: any HealthDataSource
    private(set) var targets: Targets
    /// Garmin-Tageswerte (auch für Gewicht und Ernährungsziel).
    private(set) var days: [DailyMetrics] = []
    /// Aktivitäten der letzten Tage, auch für die Session-RPE im Journal.
    private(set) var activities: [Activity] = []
    private var loadFocus: LoadFocus?
    private var noJuiceDays: Set<Date> = []
    private var journal: [JournalDay] = []
    private var ratings: [SessionRating] = []
    private var nutritionItems: [FoodLogItem] = []
    private var goals: GoalSettings?

    init(source: any HealthDataSource, targets: Targets = .standard) {
        self.source = source
        self.targets = targets
    }

    /// Holt die Daten neu aus der Quelle und baut die Kacheln.
    func refresh(now: Date = Date()) async {
        isLoading = true
        defer { isLoading = false }
        let today = calendar.startOfDay(for: now)
        let from = calendar.date(byAdding: .day, value: -DashboardBuilder.requiredHistoryDays, to: today) ?? today
        do {
            days = try await source.dailyMetrics(from: from, to: now)
            activities = try await source.activities(from: from, to: now)
            loadFocus = try await source.loadFocus(on: today)
            notes = await source.notes()
            errorMessage = nil
            lastUpdated = now
        } catch {
            notes = await source.notes()
            errorMessage = "Daten konnten nicht geladen werden: \(error.localizedDescription)"
        }
        rebuild(now: now)
    }

    /// Datenquelle wechseln (Testdaten ↔ Garmin) und sofort neu laden.
    func use(source newSource: any HealthDataSource) async {
        source = newSource
        days = []
        activities = []
        loadFocus = nil
        notes = []
        await refresh()
    }

    /// Nur die Kachel-Berechnung neu ausführen, wenn sich lokale Daten ändern
    /// („Kein Saft“, Journal, Session-RPE). Fehlende Argumente bleiben unverändert.
    func update(noJuiceDays: Set<Date>? = nil, journal: [JournalDay]? = nil, ratings: [SessionRating]? = nil, targets: Targets? = nil, now: Date = Date()) {
        if let targets { self.targets = targets }
        if let noJuiceDays { self.noJuiceDays = noJuiceDays }
        if let journal { self.journal = journal }
        if let ratings { self.ratings = ratings }
        rebuild(now: now)
    }

    /// Ernährungstagebuch und Ziele (für Tagesziel und Kachel „Ernährung“).
    func update(nutritionItems: [FoodLogItem]? = nil, goals: GoalSettings?, now: Date = Date()) {
        if let nutritionItems { self.nutritionItems = nutritionItems }
        self.goals = goals
        rebuild(now: now)
    }

    /// Tagesziel für einen Tag, `nil` ohne Körperdaten.
    func nutritionTarget(goals: GoalSettings?, items: [FoodLogItem], on day: Date) -> NutritionTarget? {
        guard let goals, let profile = goals.nutrition else { return nil }
        return NutritionDashboard.target(goals: goals, profile: profile, items: items, days: days, on: calendar.startOfDay(for: day), calendar: calendar)
    }

    /// Aktueller 7-Tage-Schnitt des Gewichts (für die Tempo-Prüfung in den Zielen).
    func currentWeightAverage(now: Date = Date()) -> Double? {
        let samples = days.compactMap { day in day.weightKg.map { DatedValue(date: day.date, value: $0) } }
        return WeightAnalysis.trend(samples: samples, on: calendar.startOfDay(for: now), goalKg: targets.goalWeightKg, calendar: calendar)?.currentAverage
    }

    private func rebuild(now: Date) {
        tiles = DashboardBuilder.build(DashboardInput(
            today: now,
            days: days,
            activities: activities,
            loadFocus: loadFocus,
            noJuiceDays: noJuiceDays,
            journal: journal,
            ratings: ratings,
            targets: targets,
            calendar: calendar
        ))
        let nutrition = NutritionDashboard.tile(goals: goals, items: nutritionItems, days: days, now: now, calendar: calendar)
        let position = (tiles.firstIndex { $0.id == .weight }).map { $0 + 1 } ?? tiles.endIndex
        tiles.insert(nutrition, at: position)
    }
}
