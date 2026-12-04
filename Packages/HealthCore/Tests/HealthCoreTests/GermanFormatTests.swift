import XCTest
@testable import HealthCore

final class GermanFormatTests: XCTestCase {
    func testDecimalUsesComma() {
        XCTAssertEqual(GermanFormat.decimal(2.5), "2,5")
        XCTAssertEqual(GermanFormat.decimal(92.44), "92,4")
        XCTAssertEqual(GermanFormat.decimal(85, fractionDigits: 0), "85")
    }

    func testSignedDecimal() {
        XCTAssertEqual(GermanFormat.signedDecimal(-0.62), "−0,6")
        XCTAssertEqual(GermanFormat.signedDecimal(1.26), "+1,3")
        XCTAssertEqual(GermanFormat.signedDecimal(0.01), "±0,0")
        XCTAssertEqual(GermanFormat.signedDecimal(-0.04), "±0,0")
    }

    func testIntegerGrouping() {
        XCTAssertEqual(GermanFormat.integer(950), "950")
        XCTAssertEqual(GermanFormat.integer(8_000), "8.000")
        XCTAssertEqual(GermanFormat.integer(1_234_567), "1.234.567")
        XCTAssertEqual(GermanFormat.signedInteger(-3), "−3")
        XCTAssertEqual(GermanFormat.signedInteger(0), "±0")
    }

    func testHoursMinutes() {
        XCTAssertEqual(GermanFormat.hoursMinutes(seconds: 27_000), "7:30 h")
        XCTAssertEqual(GermanFormat.hoursMinutes(seconds: 6 * 3600 + 52 * 60), "6:52 h")
        XCTAssertEqual(GermanFormat.hoursMinutes(seconds: 7 * 3600 + 5 * 60 + 40), "7:06 h")
    }

    func testLiters() {
        XCTAssertEqual(GermanFormat.liters(milliliters: 2_500), "2,5 l")
        XCTAssertEqual(GermanFormat.liters(milliliters: 1_870), "1,9 l")
    }
}
