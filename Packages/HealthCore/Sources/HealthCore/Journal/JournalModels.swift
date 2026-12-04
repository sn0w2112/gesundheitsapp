import Foundation

/// Morgendlicher Hooper-Index (Hooper & Mackinnon 1995): vier Items, je 1–7.
/// Bei allen Items gilt: 1 = sehr, sehr gut (bzw. gar nicht), 7 = sehr, sehr schlecht (bzw. extrem).
/// Summe 4–28, höher = schlechter erholt.
public struct HooperScores: Sendable, Equatable, Codable {
    public enum Item: String, Sendable, CaseIterable, Codable {
        case fatigue, soreness, stress, sleepQuality

        public var displayName: String {
            switch self {
            case .fatigue: return "Müdigkeit"
            case .soreness: return "Muskelkater"
            case .stress: return "Stress"
            case .sleepQuality: return "Schlafqualität"
            }
        }

        /// Beschriftung der Skalenenden (1 … 7).
        public var anchors: (low: String, high: String) {
            switch self {
            case .fatigue: return ("sehr frisch", "völlig erschöpft")
            case .soreness: return ("keiner", "extrem")
            case .stress: return ("entspannt", "extrem gestresst")
            case .sleepQuality: return ("sehr gut", "sehr schlecht")
            }
        }
    }

    public static let range = 1...7
    /// Ab diesem Wert gilt ein einzelnes Item als auffällig (Konzept Steuerung, Schritt 4).
    public static let itemAlertThreshold = 6

    public var fatigue: Int
    public var soreness: Int
    public var stress: Int
    public var sleepQuality: Int

    /// Werte außerhalb 1–7 werden auf den gültigen Bereich begrenzt.
    public init(fatigue: Int, soreness: Int, stress: Int, sleepQuality: Int) {
        self.fatigue = Self.clamp(fatigue)
        self.soreness = Self.clamp(soreness)
        self.stress = Self.clamp(stress)
        self.sleepQuality = Self.clamp(sleepQuality)
    }

    public func value(for item: Item) -> Int {
        switch item {
        case .fatigue: return fatigue
        case .soreness: return soreness
        case .stress: return stress
        case .sleepQuality: return sleepQuality
        }
    }

    public mutating func set(_ value: Int, for item: Item) {
        let clamped = Self.clamp(value)
        switch item {
        case .fatigue: fatigue = clamped
        case .soreness: soreness = clamped
        case .stress: stress = clamped
        case .sleepQuality: sleepQuality = clamped
        }
    }

    /// Hooper-Index (Summe der vier Items, 4–28).
    public var total: Int { fatigue + soreness + stress + sleepQuality }

    /// Items mit Wert ≥ 6.
    public var alertItems: [Item] {
        Item.allCases.filter { value(for: $0) >= Self.itemAlertThreshold }
    }

    private static func clamp(_ value: Int) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Abendlicher Krankheits-Check nach der „Neck-Check“-Regel (Eichner 1993; ACSM).
public enum IllnessCheck: String, Sendable, CaseIterable, Codable {
    /// Keine Symptome.
    case healthy
    /// Nur Symptome oberhalb des Halses (Schnupfen, Niesen, leichtes Halskratzen).
    case aboveNeck
    /// Symptome unterhalb des Halses oder systemisch (Fieber, Gliederschmerzen, Husten mit Auswurf, Magen-Darm).
    case belowNeckOrSystemic

    public var displayName: String {
        switch self {
        case .healthy: return "Gesund"
        case .aboveNeck: return "Nur über dem Hals"
        case .belowNeckOrSystemic: return "Unter dem Hals / Fieber"
        }
    }

    public var explanation: String {
        switch self {
        case .healthy: return "Keine Krankheitszeichen."
        case .aboveNeck: return "Schnupfen, Niesen, leichtes Halskratzen."
        case .belowNeckOrSystemic: return "Fieber, Gliederschmerzen, Brust/Husten, Magen-Darm."
        }
    }

    /// Trainingsempfehlung für den Folgetag.
    public var advice: String {
        switch self {
        case .healthy: return "Training wie geplant."
        case .aboveNeck: return "Locker möglich (GA1, kurz). Keine Intensität. Nach 10 Minuten neu bewerten."
        case .belowNeckOrSystemic: return "Training aussetzen, bis die Symptome abgeklungen sind."
        }
    }

    /// Krankheit unter dem Hals oder systemisch zählt in der Ampel (Schritt 4) als Rot.
    public var blocksTraining: Bool { self == .belowNeckOrSystemic }
}

/// Optionale Journal-Fragen, einzeln zuschaltbar.
public enum OptionalJournalItem: String, Sendable, CaseIterable, Codable {
    case lateMeal, caffeineAfter14, screenInBed

    public var displayName: String {
        switch self {
        case .lateMeal: return "Spätes Essen (< 3 h vor dem Schlafen)"
        case .caffeineAfter14: return "Koffein nach 14 Uhr"
        case .screenInBed: return "Bildschirm im Bett"
        }
    }
}

/// Ein Journal-Tag als reiner Wert (ohne SwiftData), Grundlage für Auswertungen und spätere Korrelationen.
/// `date` ist der Tagesbeginn (00:00 Uhr). Morgenwerte beschreiben die Nacht davor, Abendwerte den Tag selbst.
public struct JournalDay: Sendable, Equatable, Codable {
    public var date: Date
    public var hooper: HooperScores?
    public var illness: IllnessCheck?
    /// Anzahl Standardgetränke (ca. 10–12 g Alkohol).
    public var alcoholDrinks: Int?
    public var lateMeal: Bool?
    public var caffeineAfter14: Bool?
    public var screenInBed: Bool?

    public init(
        date: Date,
        hooper: HooperScores? = nil,
        illness: IllnessCheck? = nil,
        alcoholDrinks: Int? = nil,
        lateMeal: Bool? = nil,
        caffeineAfter14: Bool? = nil,
        screenInBed: Bool? = nil
    ) {
        self.date = date
        self.hooper = hooper
        self.illness = illness
        self.alcoholDrinks = alcoholDrinks
        self.lateMeal = lateMeal
        self.caffeineAfter14 = caffeineAfter14
        self.screenInBed = screenInBed
    }

    public var hasMorningCheck: Bool { hooper != nil }
    public var hasEveningCheck: Bool { illness != nil && alcoholDrinks != nil }
}

/// Session-RPE nach Foster et al. (2001): Anstrengung der gesamten Einheit auf der CR-10-Skala,
/// erfasst ca. 30 Minuten nach Ende. Last = RPE × Dauer in Minuten (Einheit: AU).
public struct SessionRating: Sendable, Equatable, Codable, Identifiable {
    public static let range = 1...10

    /// Garmin-Aktivitäts-ID.
    public var id: String
    public var start: Date
    public var type: ActivityType
    public var durationMinutes: Int
    public var rpe: Int

    public init(id: String, start: Date, type: ActivityType, durationMinutes: Int, rpe: Int) {
        self.id = id
        self.start = start
        self.type = type
        self.durationMinutes = max(durationMinutes, 0)
        self.rpe = min(max(rpe, Self.range.lowerBound), Self.range.upperBound)
    }

    public init(activity: Activity, rpe: Int) {
        self.init(id: activity.id, start: activity.start, type: activity.type, durationMinutes: activity.durationMinutes, rpe: rpe)
    }

    /// Trainingslast in Arbitrary Units (sRPE × min).
    public var load: Int { rpe * durationMinutes }

    /// Verbale Anker der CR-10-Skala (Foster 2001, deutsche Fassung).
    public static func label(for rpe: Int) -> String {
        switch rpe {
        case 1: return "sehr, sehr leicht"
        case 2: return "leicht"
        case 3: return "mittel"
        case 4: return "etwas schwer"
        case 5, 6: return "schwer"
        case 7, 8, 9: return "sehr schwer"
        case 10: return "maximal"
        default: return ""
        }
    }
}
