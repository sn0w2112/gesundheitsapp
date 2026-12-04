import Foundation
import SwiftData
import HealthCore

/// Abendlicher Haken zu einem Wenn-dann-Plan (Probier-Ziel), lokal in SwiftData.
@Model
final class TrialCheckEntry {
    var planId: UUID
    /// Tagesbeginn (00:00 Uhr).
    var day: Date
    var done: Bool

    init(planId: UUID, day: Date, done: Bool) {
        self.planId = planId
        self.day = day
        self.done = done
    }

    var check: TrialCheck { TrialCheck(planId: planId, day: day, done: done) }
}
