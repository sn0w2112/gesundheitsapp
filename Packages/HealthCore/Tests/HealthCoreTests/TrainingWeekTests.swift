import XCTest
@testable import HealthCore

final class TrainingWeekTests: XCTestCase {
    func testCountsOnlyTrainerSessionsOfCurrentMondayToSundayWeek() {
        let friday = day(2026, 12, 4, hour: 12)
        let activities = [
            Activity(id: "1", start: day(2026, 11, 29, hour: 18), type: .indoorCycling, durationMinutes: 60), // Sonntag davor
            Activity(id: "2", start: day(2026, 11, 30, hour: 19), type: .indoorCycling, durationMinutes: 60), // Montag
            Activity(id: "3", start: day(2026, 12, 2, hour: 18), type: .running, durationMinutes: 40),
            Activity(id: "4", start: day(2026, 12, 6, hour: 21), type: .indoorCycling, durationMinutes: 45)   // Sonntag
        ]
        XCTAssertEqual(TrainingWeek.sessions(of: .indoorCycling, in: activities, weekContaining: friday, calendar: berlin), 2)
        XCTAssertEqual(TrainingWeek.sessions(of: .running, in: activities, weekContaining: friday, calendar: berlin), 1)
    }

    func testRemainingAndElapsedDays() {
        XCTAssertEqual(TrainingWeek.remainingDays(inWeekContaining: day(2026, 12, 4, hour: 12), calendar: berlin), 3) // Fr, Sa, So
        XCTAssertEqual(TrainingWeek.elapsedDays(inWeekContaining: day(2026, 12, 4, hour: 12), calendar: berlin), 5)
        XCTAssertEqual(TrainingWeek.remainingDays(inWeekContaining: day(2026, 11, 30), calendar: berlin), 7)
        XCTAssertEqual(TrainingWeek.remainingDays(inWeekContaining: day(2026, 12, 6, hour: 23), calendar: berlin), 1)
    }

    func testReadinessLevels() {
        XCTAssertEqual(ReadinessLevel(score: 10), .poor)
        XCTAssertEqual(ReadinessLevel(score: 25), .low)
        XCTAssertEqual(ReadinessLevel(score: 68), .moderate)
        XCTAssertEqual(ReadinessLevel(score: 80), .high)
        XCTAssertEqual(ReadinessLevel(score: 97), .prime)
    }
}
