import XCTest
@testable import HealthCore

final class TestDataSourceTests: XCTestCase {
    func testDataIsReproducibleAndCoversHistory() async throws {
        let today = day(2026, 12, 4, hour: 9)
        let a = TestDataSource(today: today, calendar: berlin)
        let b = TestDataSource(today: today, calendar: berlin)
        let range = (shifted(berlin.startOfDay(for: today), days: -200), today)
        let metricsA = try await a.dailyMetrics(from: range.0, to: range.1)
        let metricsB = try await b.dailyMetrics(from: range.0, to: range.1)
        XCTAssertEqual(metricsA, metricsB)
        XCTAssertEqual(metricsA.count, TestDataSource.historyDays)
        XCTAssertEqual(metricsA.last?.date, berlin.startOfDay(for: today))
    }

    func testDashboardFromTestDataHasValuesEverywhere() async throws {
        let today = day(2026, 12, 4, hour: 9)
        let source = TestDataSource(today: today, calendar: berlin)
        let from = shifted(berlin.startOfDay(for: today), days: -DashboardBuilder.requiredHistoryDays)
        let input = DashboardInput(
            today: today,
            days: try await source.dailyMetrics(from: from, to: today),
            activities: try await source.activities(from: from, to: today),
            loadFocus: try await source.loadFocus(on: today),
            calendar: berlin
        )
        let tiles = DashboardBuilder.build(input)
        // Belastung und Belastungsfokus brauchen Session-RPE aus dem Journal (lokal), nicht aus der Quelle.
        for tile in tiles where ![.noJuice, .trainingLoad, .loadFocus].contains(tile.id) {
            XCTAssertNotEqual(tile.value, "–", "\(tile.id) ohne Wert")
        }
        let readiness = try XCTUnwrap(tiles.first { $0.id == .readiness })
        XCTAssertNotEqual(readiness.value, ReadinessColor.unknown.displayName)
        XCTAssertNotEqual(readiness.explanation?.lines.first { $0.title == "HRV-Trend" }?.status, .neutral, "90 Tage Testdaten reichen für das HRV-Band")
        let weight = try XCTUnwrap(tiles.first { $0.id == .weight })
        XCTAssertTrue(weight.detail.contains("kg/Woche"), weight.detail)
    }
}
