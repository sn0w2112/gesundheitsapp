import XCTest
@testable import HealthCore

final class StatisticsTests: XCTestCase {
    func testMeanOfEmptyIsNil() {
        XCTAssertNil(Statistics.mean([]))
        XCTAssertEqual(Statistics.mean([1, 2, 3]), 2)
    }

    func testSevenDayWindowIncludesTodayAndSixDaysBefore() {
        let today = day(2026, 12, 4)
        // Tag 0 bis −6 haben Wert 90, Tag −7 hat 200 und darf nicht mitzählen.
        var samples = (0...6).map { DatedValue(date: shifted(today, days: -$0), value: 90) }
        samples.append(DatedValue(date: shifted(today, days: -7), value: 200))
        XCTAssertEqual(Statistics.windowMean(samples, endingOn: today, calendar: berlin), 90)
    }

    func testMeasurementsOfOneDayAreAveragedFirst() {
        let today = day(2026, 12, 4)
        let samples = [
            DatedValue(date: day(2026, 12, 4, hour: 7), value: 92),
            DatedValue(date: day(2026, 12, 4, hour: 21), value: 94),
            DatedValue(date: day(2026, 12, 3, hour: 7), value: 90)
        ]
        // Tagesmittel 93 und 90 → 91,5 (nicht 92 wie beim einfachen Mittel).
        XCTAssertEqual(Statistics.windowMean(samples, endingOn: today, calendar: berlin)!, 91.5, accuracy: 0.0001)
    }

    func testMinimumDaysReturnsNilWhenTooFewMeasurements() {
        let today = day(2026, 12, 4)
        let samples = [DatedValue(date: today, value: 92), DatedValue(date: shifted(today, days: -2), value: 93)]
        XCTAssertNil(Statistics.windowMean(samples, endingOn: today, calendar: berlin, minimumDays: 3))
        XCTAssertNotNil(Statistics.windowMean(samples, endingOn: today, calendar: berlin, minimumDays: 2))
    }
}
