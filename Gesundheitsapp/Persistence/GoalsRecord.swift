import Foundation
import SwiftData
import HealthCore

/// Die Ziele aus der Zielabfrage, lokal in SwiftData. Genau ein Datensatz; der Inhalt liegt als JSON vor,
/// damit neue Zielfelder ohne SwiftData-Migration dazukommen können.
@Model
final class GoalsRecord {
    var payload: Data
    var updatedAt: Date

    init(settings: GoalSettings, at now: Date = Date()) {
        payload = (try? JSONEncoder().encode(settings)) ?? Data()
        updatedAt = now
    }

    var settings: GoalSettings? {
        try? JSONDecoder().decode(GoalSettings.self, from: payload)
    }

    func store(_ settings: GoalSettings, at now: Date = Date()) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        payload = data
        updatedAt = now
    }
}

extension ModelContext {
    /// Speichert die Ziele im einzigen Datensatz (legt ihn beim ersten Mal an).
    func saveGoals(_ settings: GoalSettings, existing: GoalsRecord?) {
        if let existing {
            existing.store(settings)
        } else {
            insert(GoalsRecord(settings: settings))
        }
        try? save()
    }
}
