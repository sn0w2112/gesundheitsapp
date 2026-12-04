import XCTest
@testable import HealthCore

final class TrainingLoadTests: XCTestCase {
    private func rating(_ date: Date, rpe: Int, minutes: Int, type: ActivityType = .indoorCycling, id: String? = nil) -> SessionRating {
        SessionRating(id: id ?? "\(date.timeIntervalSince1970)-\(type.rawValue)", start: date, type: type, durationMinutes: minutes, rpe: rpe)
    }

    func testNoRatingsGivesNoStatus() {
        XCTAssertNil(TrainingLoad.status([], on: day(2026, 12, 20), calendar: berlin))
    }

    func testExponentialAveragesFollowPMCFormula() {
        let start = day(2026, 12, 1)
        // Einzelne Einheit 60 min × RPE 5 = 300 AU am 1.12.
        let series = TrainingLoad.series([rating(start.addingTimeInterval(18 * 3600), rpe: 5, minutes: 60)], through: shifted(start, days: 1), calendar: berlin)
        XCTAssertEqual(series.count, 2)
        XCTAssertEqual(series[0].load, 300)
        XCTAssertEqual(series[0].fitness, 300.0 / 42, accuracy: 0.0001)
        XCTAssertEqual(series[0].fatigue, 300.0 / 7, accuracy: 0.0001)
        // Tag ohne Training: beide klingen ab.
        XCTAssertEqual(series[1].load, 0)
        XCTAssertEqual(series[1].fitness, 300.0 / 42 * (41.0 / 42), accuracy: 0.0001)
        XCTAssertEqual(series[1].fatigue, 300.0 / 7 * (6.0 / 7), accuracy: 0.0001)
    }

    func testStatusUsesYesterdayEveningAndFlagsWarmup() throws {
        let first = day(2026, 12, 1)
        let today = shifted(first, days: 2)
        let ratings = [
            rating(first.addingTimeInterval(18 * 3600), rpe: 5, minutes: 60),
            rating(today.addingTimeInterval(7 * 3600), rpe: 4, minutes: 30)
        ]
        let status = try XCTUnwrap(TrainingLoad.status(ratings, on: today, calendar: berlin))
        XCTAssertEqual(status.daysOfData, 3)
        XCTAssertTrue(status.isWarmingUp)
        XCTAssertFalse(status.isFatigueHigh, "In der Anlaufphase kein Form-Signal")
        XCTAssertEqual(status.todayLoad, 120)
        XCTAssertEqual(status.last7DaysLoad, 420)
        // Stand gestern Abend: heutige Einheit zählt noch nicht.
        XCTAssertEqual(status.fatigue, 300.0 / 7 * (6.0 / 7), accuracy: 0.0001)
    }

    func testHighFatigueAfterSteadyPhaseAndHardWeek() throws {
        let first = day(2026, 10, 1)
        var ratings: [SessionRating] = []
        // 12 Wochen gleichmäßig 300 AU jeden zweiten Tag, dann 7 Tage täglich 600 AU.
        for offset in stride(from: 0, to: 84, by: 2) {
            ratings.append(rating(shifted(first, days: offset).addingTimeInterval(18 * 3600), rpe: 5, minutes: 60))
        }
        for offset in 84..<91 {
            ratings.append(rating(shifted(first, days: offset).addingTimeInterval(18 * 3600), rpe: 6, minutes: 100))
        }
        let steady = try XCTUnwrap(TrainingLoad.status(ratings, on: shifted(first, days: 84), calendar: berlin))
        XCTAssertFalse(steady.isWarmingUp)
        XCTAssertFalse(steady.isFatigueHigh)
        let afterBlock = try XCTUnwrap(TrainingLoad.status(ratings, on: shifted(first, days: 91), calendar: berlin))
        XCTAssertTrue(afterBlock.isFatigueHigh)
        XCTAssertLessThan(afterBlock.form, 0)
    }
}

final class IntensityDistributionTests: XCTestCase {
    func testZonesBySessionRPE() {
        XCTAssertEqual(IntensityDistribution.Zone(rpe: 1), .easy)
        XCTAssertEqual(IntensityDistribution.Zone(rpe: 4), .easy)
        XCTAssertEqual(IntensityDistribution.Zone(rpe: 5), .moderate)
        XCTAssertEqual(IntensityDistribution.Zone(rpe: 6), .moderate)
        XCTAssertEqual(IntensityDistribution.Zone(rpe: 7), .hard)
        XCTAssertEqual(IntensityDistribution.Zone(rpe: 10), .hard)
    }

    func testOnlyEnduranceWithinWindowCounts() {
        let today = day(2026, 12, 20, hour: 20)
        let ratings = [
            SessionRating(id: "a", start: day(2026, 12, 19, hour: 18), type: .indoorCycling, durationMinutes: 60, rpe: 3),
            SessionRating(id: "b", start: day(2026, 12, 17, hour: 18), type: .running, durationMinutes: 40, rpe: 8),
            SessionRating(id: "c", start: day(2026, 12, 15, hour: 18), type: .gravelCycling, durationMinutes: 100, rpe: 4),
            SessionRating(id: "d", start: day(2026, 12, 16, hour: 18), type: .strength, durationMinutes: 45, rpe: 8),
            SessionRating(id: "e", start: day(2026, 11, 1, hour: 18), type: .running, durationMinutes: 60, rpe: 9)
        ]
        let activities = [Activity(id: "x", start: day(2026, 12, 18, hour: 7), type: .commuteCycling, durationMinutes: 30)]
        let distribution = IntensityDistribution.compute(ratings: ratings, activities: activities, on: today, calendar: berlin)
        XCTAssertEqual(distribution.sessions, 3)
        XCTAssertEqual(distribution.totalMinutes, 200)
        XCTAssertEqual(distribution.share(.easy), 0.8, accuracy: 0.0001)
        XCTAssertEqual(distribution.unratedSessions, 1)
        XCTAssertTrue(distribution.hasEnoughData)
        XCTAssertTrue(distribution.meetsTarget)
    }
}

final class DailyReadinessTests: XCTestCase {
    let today = day(2026, 12, 20)

    /// 60 ruhige Tage: HRV um 50 ms (leicht schwankend), Ruhepuls 50, Schlaf 7:45 h.
    private func calmDays(count: Int = 61) -> [DailyMetrics] {
        (0..<count).map { offset in
            DailyMetrics(
                date: shifted(today, days: -offset),
                sleepSeconds: 7 * 3600 + 45 * 60,
                hrvOvernightMs: [46.0, 50, 54][offset % 3],
                restingHeartRate: 50
            )
        }
    }

    private func assess(days: [DailyMetrics], journal: [JournalDay] = [], ratings: [SessionRating] = [], activities: [Activity] = []) -> ReadinessAssessment {
        DailyReadiness.assess(ReadinessInput(today: today.addingTimeInterval(8 * 3600), days: days, journal: journal, ratings: ratings, activities: activities, calendar: berlin))
    }

    private func replacing(_ days: [DailyMetrics], lastDays: Int, _ change: (inout DailyMetrics) -> Void) -> [DailyMetrics] {
        days.map { metrics in
            var copy = metrics
            if metrics.date > shifted(today, days: -lastDays) { change(&copy) }
            return copy
        }
    }

    func testNoDataIsUnknown() {
        let result = assess(days: [])
        XCTAssertEqual(result.color, .unknown)
        XCTAssertEqual(result.evaluated.count, 0)
    }

    func testCalmDaysAreGreen() {
        let result = assess(days: calmDays(), journal: [JournalDay(date: shifted(today, days: -1), illness: .healthy)])
        XCTAssertEqual(result.color, .green)
        XCTAssertEqual(result.signal(.hrv)?.level, .ok)
        XCTAssertEqual(result.signal(.restingHeartRate)?.level, .ok)
        XCTAssertEqual(result.signal(.sleep)?.level, .ok)
        XCTAssertEqual(result.signal(.illness)?.level, .ok)
    }

    func testWarmupWithoutHRVBandIsNamed() {
        let result = assess(days: calmDays(count: 10))
        XCTAssertEqual(result.signal(.hrv)?.level, .unavailable)
        XCTAssertEqual(result.signal(.restingHeartRate)?.level, .unavailable)
        XCTAssertEqual(result.color, .green, "Schlaf ist auswertbar und unauffällig")
        XCTAssertTrue(result.notes.contains { $0.hasPrefix("HRV-Normalband im Aufbau") })
    }

    func testIllnessBelowNeckIsAlwaysRed() {
        let result = assess(days: calmDays(), journal: [JournalDay(date: shifted(today, days: -1), illness: .belowNeckOrSystemic)])
        XCTAssertEqual(result.color, .red)
        XCTAssertEqual(result.signal(.illness)?.level, .critical)
    }

    func testTodaysEveningCheckWinsOverYesterday() {
        let journal = [
            JournalDay(date: shifted(today, days: -1), illness: .belowNeckOrSystemic),
            JournalDay(date: today, illness: .healthy)
        ]
        XCTAssertEqual(assess(days: calmDays(), journal: journal).signal(.illness)?.level, .ok)
    }

    func testAboveNeckIsOneWarningYellowGreen() {
        let result = assess(days: calmDays(), journal: [JournalDay(date: shifted(today, days: -1), illness: .aboveNeck)])
        XCTAssertEqual(result.color, .yellowGreen)
        XCTAssertEqual(result.trigger, "Auslöser: Krankheit")
    }

    func testShortSleepPlusHooperIsYellow() {
        var days = calmDays()
        days[0].sleepSeconds = 5 * 3600 + 30 * 60
        let journal = [JournalDay(date: today, hooper: HooperScores(fatigue: 6, soreness: 2, stress: 2, sleepQuality: 5))]
        let result = assess(days: days, journal: journal)
        XCTAssertEqual(result.signal(.sleep)?.level, .warning)
        XCTAssertEqual(result.signal(.hooper)?.level, .warning)
        XCTAssertEqual(result.color, .yellow)
    }

    func testThreeNightAverageBelowSevenHours() {
        let days = replacing(calmDays(), lastDays: 3) { $0.sleepSeconds = 6 * 3600 + 40 * 60 }
        XCTAssertEqual(assess(days: days).signal(.sleep)?.level, .warning)
    }

    func testLowHRVTrendAloneIsWarning() {
        let days = replacing(calmDays(), lastDays: 7) { $0.hrvOvernightMs = 40 }
        let result = assess(days: days)
        XCTAssertEqual(result.signal(.hrv)?.level, .warning)
        XCTAssertEqual(result.color, .yellowGreen)
    }

    func testLowHRVPlusRestingHeartRateIsRed() {
        var days = replacing(calmDays(), lastDays: 7) { $0.hrvOvernightMs = 40 }
        days[0].restingHeartRate = 56
        let result = assess(days: days)
        XCTAssertEqual(result.color, .red)
        XCTAssertEqual(result.signal(.hrv)?.level, .critical)
        XCTAssertEqual(result.signal(.restingHeartRate)?.level, .critical)
    }

    func testAlcoholExplainsButDoesNotChangeColor() {
        var days = calmDays()
        days[0].restingHeartRate = 56
        let journal = [JournalDay(date: shifted(today, days: -1), illness: .healthy, alcoholDrinks: 3)]
        let result = assess(days: days, journal: journal)
        XCTAssertEqual(result.color, .yellowGreen)
        XCTAssertTrue(result.notes.contains { $0.contains("Alkohol") })
    }

    func testUnratedSessionsAreMentioned() {
        let activity = Activity(id: "1", start: shifted(today, days: -2).addingTimeInterval(18 * 3600), type: .indoorCycling, durationMinutes: 60)
        let result = assess(days: calmDays(), activities: [activity])
        XCTAssertTrue(result.notes.contains { $0.contains("ohne Session-RPE") })
    }
}
