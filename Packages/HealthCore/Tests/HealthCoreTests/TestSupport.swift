import Foundation
@testable import HealthCore

/// Fester Kalender für Tests (Europe/Berlin, Wochenbeginn Montag).
let berlin: Calendar = {
    var calendar = Calendar.germanWeek
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}()

func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
    berlin.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

func shifted(_ date: Date, days: Int) -> Date {
    berlin.date(byAdding: .day, value: days, to: date)!
}
