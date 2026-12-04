import XCTest
@testable import HealthCore

final class JournalTests: XCTestCase {
    // MARK: Hooper

    func testHooperTotalAndClamping() {
        let scores = HooperScores(fatigue: 0, soreness: 3, stress: 9, sleepQuality: 4)
        XCTAssertEqual(scores.fatigue, 1)
        XCTAssertEqual(scores.stress, 7)
        XCTAssertEqual(scores.total, 15)
        XCTAssertEqual(scores.alertItems, [.stress])
    }

    func testHooperSetUpdatesItem() {
        var scores = HooperScores(fatigue: 2, soreness: 2, stress: 2, sleepQuality: 2)
        scores.set(6, for: .sleepQuality)
        XCTAssertEqual(scores.value(for: .sleepQuality), 6)
        XCTAssertEqual(scores.alertItems, [.sleepQuality])
    }

    func testBaselineNeedsMinimumEntriesAndExcludesTheDayItself() {
        let today = day(2026, 12, 20)
        let sixDays = (1...6).map { JournalDay(date: shifted(today, days: -$0), hooper: .init(fatigue: 3, soreness: 3, stress: 3, sleepQuality: 3)) }
        XCTAssertNil(JournalEvaluation.hooperBaseline(sixDays, before: today, calendar: berlin))

        let withToday = sixDays + [JournalDay(date: today, hooper: .init(fatigue: 7, soreness: 7, stress: 7, sleepQuality: 7))]
        XCTAssertNil(JournalEvaluation.hooperBaseline(withToday, before: today, calendar: berlin), "Der bewertete Tag zählt nicht zur Basis")
    }

    func testBaselineMeanAndSampleStandardDeviation() {
        let today = day(2026, 12, 20)
        // Summen 10, 12, 14, 10, 12, 14, 12 → Mittel 12, Stichproben-SD = sqrt(16/6)
        let totals = [10, 12, 14, 10, 12, 14, 12]
        let days = totals.enumerated().map { index, total in
            JournalDay(date: shifted(today, days: -(index + 1)), hooper: scores(total: total))
        }
        let baseline = JournalEvaluation.hooperBaseline(days, before: today, calendar: berlin)
        XCTAssertEqual(baseline?.entries, 7)
        XCTAssertEqual(baseline?.mean ?? 0, 12, accuracy: 0.0001)
        XCTAssertEqual(baseline?.standardDeviation ?? 0, (16.0 / 6.0).squareRoot(), accuracy: 0.0001)
    }

    func testBaselineIgnoresEntriesOutsideWindow() {
        let today = day(2026, 12, 20)
        let old = (29...40).map { JournalDay(date: shifted(today, days: -$0), hooper: scores(total: 12)) }
        XCTAssertNil(JournalEvaluation.hooperBaseline(old, before: today, calendar: berlin))
    }

    func testAssessmentFlagsElevatedTotal() {
        let today = day(2026, 12, 20)
        var days = [10, 12, 14, 10, 12, 14, 12].enumerated().map { index, total in
            JournalDay(date: shifted(today, days: -(index + 1)), hooper: scores(total: total))
        }
        days.append(JournalDay(date: today, hooper: scores(total: 14))) // Schwelle ≈ 13,63
        let assessment = JournalEvaluation.assessHooper(days, on: day(2026, 12, 20, hour: 8), calendar: berlin)
        XCTAssertEqual(assessment?.total, 14)
        XCTAssertEqual(assessment?.totalElevated, true)
        XCTAssertEqual(assessment?.isWarning, true)
    }

    func testAssessmentWithoutBaselineWarnsOnlyOnSingleItem() {
        let today = day(2026, 12, 20)
        let calm = [JournalDay(date: today, hooper: .init(fatigue: 4, soreness: 4, stress: 4, sleepQuality: 4))]
        XCTAssertEqual(JournalEvaluation.assessHooper(calm, on: today, calendar: berlin)?.isWarning, false)

        let sore = [JournalDay(date: today, hooper: .init(fatigue: 2, soreness: 6, stress: 2, sleepQuality: 2))]
        XCTAssertEqual(JournalEvaluation.assessHooper(sore, on: today, calendar: berlin)?.isWarning, true)

        XCTAssertNil(JournalEvaluation.assessHooper([], on: today, calendar: berlin))
    }

    // MARK: Krankheit

    func testNeckCheck() {
        XCTAssertFalse(IllnessCheck.healthy.blocksTraining)
        XCTAssertFalse(IllnessCheck.aboveNeck.blocksTraining)
        XCTAssertTrue(IllnessCheck.belowNeckOrSystemic.blocksTraining)
    }

    func testMorningAndEveningCompleteness() {
        var entry = JournalDay(date: day(2026, 12, 20))
        XCTAssertFalse(entry.hasMorningCheck)
        XCTAssertFalse(entry.hasEveningCheck)
        entry.illness = .healthy
        XCTAssertFalse(entry.hasEveningCheck, "Alkohol fehlt noch")
        entry.alcoholDrinks = 0
        XCTAssertTrue(entry.hasEveningCheck)
    }

    // MARK: Session-RPE

    func testSessionLoadIsRPETimesMinutes() {
        let activity = Activity(id: "a", start: day(2026, 12, 20, hour: 18), type: .indoorCycling, durationMinutes: 60)
        let rating = SessionRating(activity: activity, rpe: 4)
        XCTAssertEqual(rating.load, 240)
        XCTAssertEqual(SessionRating(activity: activity, rpe: 15).rpe, 10)
        XCTAssertEqual(SessionRating(activity: activity, rpe: 0).rpe, 1)
        XCTAssertEqual(SessionRating.label(for: 5), "schwer")
    }

    func testUnratedActivitiesNewestFirst() {
        let monday = day(2026, 12, 14)
        let activities = [
            Activity(id: "old", start: shifted(monday, days: -1), type: .running, durationMinutes: 30),
            Activity(id: "a", start: day(2026, 12, 14, hour: 18), type: .strength, durationMinutes: 30),
            Activity(id: "b", start: day(2026, 12, 15, hour: 19), type: .indoorCycling, durationMinutes: 60),
            Activity(id: "c", start: day(2026, 12, 16, hour: 7), type: .commuteCycling, durationMinutes: 35)
        ]
        let ratings = [SessionRating(activity: activities[2], rpe: 3)]
        let open = JournalEvaluation.unratedActivities(activities, ratings: ratings, since: monday)
        XCTAssertEqual(open.map(\.id), ["c", "a"])
    }

    func testDailyLoadSumsPerDay() {
        let ratings = [
            SessionRating(id: "1", start: day(2026, 12, 14, hour: 7), type: .commuteCycling, durationMinutes: 30, rpe: 2),
            SessionRating(id: "2", start: day(2026, 12, 14, hour: 18), type: .strength, durationMinutes: 40, rpe: 6),
            SessionRating(id: "3", start: day(2026, 12, 15, hour: 19), type: .indoorCycling, durationMinutes: 60, rpe: 4)
        ]
        let load = JournalEvaluation.dailyLoad(ratings, calendar: berlin)
        XCTAssertEqual(load[day(2026, 12, 14)], 60 + 240)
        XCTAssertEqual(load[day(2026, 12, 15)], 240)
    }

    // MARK: Hilfen

    private func scores(total: Int) -> HooperScores {
        // Verteilt die Summe gleichmäßig auf die vier Items (Summe 4–28).
        let base = total / 4
        let rest = total % 4
        let values = (0..<4).map { base + ($0 < rest ? 1 : 0) }
        return HooperScores(fatigue: values[0], soreness: values[1], stress: values[2], sleepQuality: values[3])
    }
}
