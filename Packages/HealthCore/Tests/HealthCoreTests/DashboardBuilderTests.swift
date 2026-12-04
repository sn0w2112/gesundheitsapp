import XCTest
@testable import HealthCore

final class DashboardBuilderTests: XCTestCase {
    private let today = day(2026, 12, 4, hour: 9) // Freitag

    private func week(_ make: (Int) -> DailyMetrics) -> [DailyMetrics] {
        (0..<14).map { make($0) } // Index 0 = heute, 13 = vor 13 Tagen
    }

    private func tile(_ kind: TileKind, _ tiles: [DashboardTile]) -> DashboardTile {
        tiles.first { $0.id == kind }!
    }

    func testAllTilesInFixedOrder() {
        let tiles = DashboardBuilder.build(DashboardInput(today: today, days: [], activities: [], loadFocus: nil, calendar: berlin))
        XCTAssertEqual(tiles.map(\.id), TileKind.allCases.filter { $0 != .nutrition })
    }

    func testEmptyDataGivesNeutralTiles() {
        let tiles = DashboardBuilder.build(DashboardInput(today: today, days: [], activities: [], loadFocus: nil, calendar: berlin))
        XCTAssertEqual(tile(.sleep, tiles).value, "–")
        XCTAssertEqual(tile(.weight, tiles).status, .neutral)
        XCTAssertEqual(tile(.hrv, tiles).status, .neutral)
    }

    func testSleepUsesSevenDayAverageForStatus() {
        let start = berlin.startOfDay(for: today)
        // Letzte Nacht nur 6:00 h, aber Ø 7 Tage über 7:30 h.
        let days = week { index in
            DailyMetrics(date: shifted(start, days: -index), sleepSeconds: index == 0 ? 6 * 3600 : 8 * 3600)
        }
        let sleep = tile(.sleep, DashboardBuilder.build(DashboardInput(today: today, days: days, activities: [], loadFocus: nil, calendar: berlin)))
        XCTAssertEqual(sleep.value, "6:00 h")
        XCTAssertEqual(sleep.detail, "Ø 7 Tage 7:43 h · Ziel Ø 7:30 h")
        XCTAssertEqual(sleep.status, .good)
    }

    func testStepsAndHydration() {
        let start = berlin.startOfDay(for: today)
        let days = week { index in
            DailyMetrics(date: shifted(start, days: -index), steps: index == 0 ? 4_000 : 6_000, hydrationMl: 2_600)
        }
        let tiles = DashboardBuilder.build(DashboardInput(today: today, days: days, activities: [], loadFocus: nil, calendar: berlin))
        let steps = tile(.steps, tiles)
        XCTAssertEqual(steps.value, "4.000")
        XCTAssertEqual(steps.progress, 0.5)
        XCTAssertEqual(steps.status, .alert) // Ø 5.714 < 80 % von 8.000
        XCTAssertEqual(tile(.hydration, tiles).value, "2,6 l")
        XCTAssertEqual(tile(.hydration, tiles).status, .good)
    }

    func testRestingHeartRateComparedToBaseline() {
        let start = berlin.startOfDay(for: today)
        let days = week { index in DailyMetrics(date: shifted(start, days: -index), restingHeartRate: index == 0 ? 57 : 51) }
        let rhr = tile(.restingHeartRate, DashboardBuilder.build(DashboardInput(today: today, days: days, activities: [], loadFocus: nil, calendar: berlin)))
        XCTAssertEqual(rhr.value, "57 bpm")
        XCTAssertEqual(rhr.detail, "Basis 7 Tage 51 bpm · +6")
        XCTAssertEqual(rhr.status, .alert)
    }

    func testTrainerTileOnFridayWithOneSession() {
        let activities = [Activity(id: "1", start: day(2026, 12, 1, hour: 19), type: .indoorCycling, durationMinutes: 60)]
        let trainer = tile(.trainer, DashboardBuilder.build(DashboardInput(today: today, days: [], activities: activities, loadFocus: nil, calendar: berlin)))
        XCTAssertEqual(trainer.value, "1 / 2")
        XCTAssertEqual(trainer.detail, "Noch 1 offen · 3 Tage übrig (Mo–So)")
        XCTAssertEqual(trainer.status, .neutral)
    }

    func testWeightTile() {
        let start = berlin.startOfDay(for: today)
        let days = week { index in DailyMetrics(date: shifted(start, days: -index), weightKg: 92 + 0.1 * Double(index)) }
        let weight = tile(.weight, DashboardBuilder.build(DashboardInput(today: today, days: days, activities: [], loadFocus: nil, calendar: berlin)))
        XCTAssertEqual(weight.value, "92,3 kg")
        XCTAssertEqual(weight.detail, "−0,7 kg/Woche (−0,8 %) · noch 7,3 kg bis 85 kg")
        XCTAssertEqual(weight.status, .good)
        XCTAssertEqual(weight.progress!, 0.27, accuracy: 0.0001)
    }

    func testNoJuiceCountsCurrentWeekOnly() {
        let marked: Set<Date> = [day(2026, 11, 29), day(2026, 11, 30), day(2026, 12, 2), day(2026, 12, 4)]
        let noJuice = tile(.noJuice, DashboardBuilder.build(DashboardInput(today: today, days: [], activities: [], loadFocus: nil, noJuiceDays: marked, calendar: berlin)))
        XCTAssertEqual(noJuice.value, "Geschafft")
        XCTAssertEqual(noJuice.detail, "Diese Woche 3 von 5 Tagen")
    }

    func testLoadFocusOwnDistributionAndGarminComparison() {
        let focus = LoadFocus(
            lowAerobic: .init(load: 430, targetRange: 300...620),
            highAerobic: .init(load: 160, targetRange: 210...470),
            anaerobic: .init(load: 45, targetRange: 0...160)
        )
        let few = tile(.loadFocus, DashboardBuilder.build(DashboardInput(today: today, days: [], activities: [], loadFocus: focus, calendar: berlin)))
        XCTAssertEqual(few.value, "–")
        XCTAssertEqual(few.status, .neutral)
        XCTAssertTrue(few.explanation?.notes.contains { $0.hasPrefix("Garmin zum Vergleich") } ?? false)

        let ratings = [
            SessionRating(id: "1", start: day(2026, 12, 1, hour: 18), type: .indoorCycling, durationMinutes: 60, rpe: 7),
            SessionRating(id: "2", start: day(2026, 12, 2, hour: 18), type: .running, durationMinutes: 40, rpe: 8),
            SessionRating(id: "3", start: day(2026, 12, 3, hour: 18), type: .indoorCycling, durationMinutes: 60, rpe: 3)
        ]
        let hard = tile(.loadFocus, DashboardBuilder.build(DashboardInput(today: today, days: [], activities: [], loadFocus: nil, ratings: ratings, calendar: berlin)))
        XCTAssertEqual(hard.value, "Zu viel Intensität")
        XCTAssertEqual(hard.status, .caution)
        XCTAssertTrue(hard.detail.hasPrefix("Locker 38 % · Mittel 0 % · Hart 63 %"), hard.detail)
    }

    func testReadinessTileShowsColorTriggerAndSignals() {
        let start = berlin.startOfDay(for: today)
        let days = week { index in DailyMetrics(date: shifted(start, days: -index), sleepSeconds: 8 * 3600) }
        let journal = [JournalDay(date: shifted(start, days: -1), illness: .belowNeckOrSystemic)]
        let tile = tile(.readiness, DashboardBuilder.build(DashboardInput(today: today, days: days, activities: [], loadFocus: nil, journal: journal, calendar: berlin)))
        XCTAssertEqual(tile.value, "Rot")
        XCTAssertEqual(tile.status, .alert)
        XCTAssertTrue(tile.detail.contains("Auslöser: Krankheit"), tile.detail)
        XCTAssertEqual(tile.explanation?.lines.map(\.title), ["Krankheit", "HRV-Trend", "Ruhepuls", "Schlaf", "Hooper-Index", "Form"])
    }

    func testTrainingLoadTileWarmup() {
        let ratings = [SessionRating(id: "1", start: day(2026, 12, 3, hour: 18), type: .indoorCycling, durationMinutes: 60, rpe: 4)]
        let tile = tile(.trainingLoad, DashboardBuilder.build(DashboardInput(today: today, days: [], activities: [], loadFocus: nil, ratings: ratings, calendar: berlin)))
        XCTAssertEqual(tile.status, .neutral)
        XCTAssertTrue(tile.detail.contains("Anlaufphase: 2 von 28 Tagen"), tile.detail)
        XCTAssertTrue(tile.value.hasPrefix("Form "))
    }
}
