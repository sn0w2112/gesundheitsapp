import XCTest
@testable import HealthCore

final class WeightTrendTests: XCTestCase {
    /// 21 Tage linearer Verlauf, letzter Tag ist `today`.
    private func linear(start: Double, perDay: Double, today: Date) -> [DatedValue] {
        (0..<21).map { index in
            DatedValue(date: shifted(today, days: index - 20), value: start + perDay * Double(index))
        }
    }

    func testSevenDayAverageAndWeeklyChange() throws {
        let today = day(2026, 12, 4)
        let trend = try XCTUnwrap(WeightAnalysis.trend(samples: linear(start: 95, perDay: -0.1, today: today), on: today, goalKg: 85, calendar: berlin))
        XCTAssertEqual(trend.currentAverage, 93.3, accuracy: 0.0001)   // Tage 14–20
        XCTAssertEqual(trend.previousAverage!, 94.0, accuracy: 0.0001) // Tage 7–13
        XCTAssertEqual(trend.weeklyChangeKg!, -0.7, accuracy: 0.0001)
        XCTAssertEqual(trend.remainingKg, 8.3, accuracy: 0.0001)
        XCTAssertEqual(trend.weeksToGoal!, 8.3 / 0.7, accuracy: 0.0001)
        XCTAssertEqual(trend.evaluation(), .onTrack) // −0,74 % pro Woche
    }

    func testTooFastLoss() throws {
        let today = day(2026, 12, 4)
        let trend = try XCTUnwrap(WeightAnalysis.trend(samples: linear(start: 95, perDay: -0.2, today: today), on: today, goalKg: 85, calendar: berlin))
        XCTAssertEqual(trend.evaluation(), .tooFast) // −1,4 kg ≈ −1,5 %
    }

    func testTooSlowAndNotLosing() throws {
        let today = day(2026, 12, 4)
        let slow = try XCTUnwrap(WeightAnalysis.trend(samples: linear(start: 95, perDay: -0.03, today: today), on: today, goalKg: 85, calendar: berlin))
        XCTAssertEqual(slow.evaluation(), .tooSlow)
        let flat = try XCTUnwrap(WeightAnalysis.trend(samples: linear(start: 95, perDay: 0.01, today: today), on: today, goalKg: 85, calendar: berlin))
        XCTAssertEqual(flat.evaluation(), .notLosing)
    }

    func testGoalReached() {
        XCTAssertEqual(WeightTrend(currentAverage: 84.8, previousAverage: 85.3, goalKg: 85).evaluation(), .goalReached)
    }

    func testWithoutPreviousWeekThereIsNoRate() throws {
        let today = day(2026, 12, 4)
        let samples = (0..<5).map { DatedValue(date: shifted(today, days: -$0), value: 92) }
        let trend = try XCTUnwrap(WeightAnalysis.trend(samples: samples, on: today, goalKg: 85, calendar: berlin))
        XCTAssertNil(trend.previousAverage)
        XCTAssertEqual(trend.evaluation(), .insufficientData)
    }

    func testTooFewMeasurementsGivesNoTrend() {
        let today = day(2026, 12, 4)
        let samples = [DatedValue(date: today, value: 92), DatedValue(date: shifted(today, days: -1), value: 92.2)]
        XCTAssertNil(WeightAnalysis.trend(samples: samples, on: today, goalKg: 85, calendar: berlin))
    }
}
