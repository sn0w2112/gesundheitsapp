import Foundation
import SwiftData
import HealthCore

/// Journal eines Tages, lokal in SwiftData. Felder sind optional, damit „nicht erfasst“ von „0“ unterscheidbar bleibt.
/// Morgenwerte (Hooper) beschreiben die Nacht davor, Abendwerte den Tag selbst.
@Model
final class JournalEntry {
    /// Tagesbeginn (00:00 Uhr).
    @Attribute(.unique) var day: Date

    // Morgen: Hooper-Index, je 1–7
    var fatigue: Int?
    var soreness: Int?
    var stress: Int?
    var sleepQuality: Int?
    var morningLoggedAt: Date?

    // Abend
    var illnessRaw: String?
    var alcoholDrinks: Int?
    var eveningLoggedAt: Date?

    // Optional zuschaltbar
    var lateMeal: Bool?
    var caffeineAfter14: Bool?
    var screenInBed: Bool?

    init(day: Date) {
        self.day = day
    }

    func hooperValue(_ item: HooperScores.Item) -> Int? {
        switch item {
        case .fatigue: return fatigue
        case .soreness: return soreness
        case .stress: return stress
        case .sleepQuality: return sleepQuality
        }
    }

    func setHooperValue(_ value: Int, for item: HooperScores.Item, at now: Date = Date()) {
        switch item {
        case .fatigue: fatigue = value
        case .soreness: soreness = value
        case .stress: stress = value
        case .sleepQuality: sleepQuality = value
        }
        if hooper != nil { morningLoggedAt = now }
    }

    var illness: IllnessCheck? {
        get { illnessRaw.flatMap(IllnessCheck.init(rawValue:)) }
        set { illnessRaw = newValue?.rawValue }
    }

    func optionalAnswer(_ item: OptionalJournalItem) -> Bool? {
        switch item {
        case .lateMeal: return lateMeal
        case .caffeineAfter14: return caffeineAfter14
        case .screenInBed: return screenInBed
        }
    }

    func setOptionalAnswer(_ value: Bool?, for item: OptionalJournalItem) {
        switch item {
        case .lateMeal: lateMeal = value
        case .caffeineAfter14: caffeineAfter14 = value
        case .screenInBed: screenInBed = value
        }
    }

    /// Vollständiger Hooper-Index, sobald alle vier Items erfasst sind.
    var hooper: HooperScores? {
        guard let fatigue, let soreness, let stress, let sleepQuality else { return nil }
        return HooperScores(fatigue: fatigue, soreness: soreness, stress: stress, sleepQuality: sleepQuality)
    }

    /// Reiner Wert für Auswertungen im Kernpaket.
    var journalDay: JournalDay {
        JournalDay(
            date: day,
            hooper: hooper,
            illness: illness,
            alcoholDrinks: alcoholDrinks,
            lateMeal: lateMeal,
            caffeineAfter14: caffeineAfter14,
            screenInBed: screenInBed
        )
    }
}

/// Session-RPE einer Garmin-Aktivität (Foster 2001). Dauer und Typ werden mitgespeichert,
/// damit die Last auch ohne erneuten Garmin-Abruf berechenbar bleibt.
@Model
final class SessionRatingEntry {
    @Attribute(.unique) var activityId: String
    var start: Date
    var typeRaw: String
    var durationMinutes: Int
    var rpe: Int
    var ratedAt: Date

    init(activity: Activity, rpe: Int, ratedAt: Date = Date()) {
        self.activityId = activity.id
        self.start = activity.start
        self.typeRaw = activity.type.rawValue
        self.durationMinutes = activity.durationMinutes
        self.rpe = rpe
        self.ratedAt = ratedAt
    }

    var rating: SessionRating {
        SessionRating(
            id: activityId,
            start: start,
            type: ActivityType(rawValue: typeRaw) ?? .other,
            durationMinutes: durationMinutes,
            rpe: rpe
        )
    }
}
