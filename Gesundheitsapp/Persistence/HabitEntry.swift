import Foundation
import SwiftData

/// Lokal gespeicherte Tages-Haken (vorerst nur „Kein Saft“). Liegt in SwiftData auf dem Gerät.
@Model
final class HabitEntry {
    /// Tagesbeginn (00:00 Uhr).
    @Attribute(.unique) var day: Date
    var noJuice: Bool

    init(day: Date, noJuice: Bool) {
        self.day = day
        self.noJuice = noJuice
    }
}
