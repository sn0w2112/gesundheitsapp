import Foundation

public enum TileStatus: Sendable, Equatable {
    /// Ziel erreicht bzw. im grünen Bereich.
    case good
    /// Knapp daneben oder Hinweis.
    case caution
    /// Deutlich daneben.
    case alert
    /// Leichter Hinweis (Ampel Gelb-Grün).
    case mild
    /// Keine Bewertung (zu wenig Daten oder Tag noch nicht vorbei).
    case neutral
}

public enum TileKind: String, Sendable, CaseIterable, Codable {
    case readiness, sleep, hrv, restingHeartRate, steps, trainer, weight, hydration, noJuice, trainingLoad, loadFocus, nutrition
}

/// Ausführliche Begründung einer Kachel („Warum?“): einzelne Prüfungen, Hinweise und Quellen.
public struct TileExplanation: Sendable, Equatable {
    public struct Line: Sendable, Equatable, Identifiable {
        public var title: String
        public var value: String
        public var text: String
        public var status: TileStatus
        public var source: String?
        public var id: String { title }

        public init(title: String, value: String, text: String, status: TileStatus, source: String? = nil) {
            self.title = title
            self.value = value
            self.text = text
            self.status = status
            self.source = source
        }
    }

    public var summary: String
    public var lines: [Line]
    public var notes: [String]

    public init(summary: String, lines: [Line] = [], notes: [String] = []) {
        self.summary = summary
        self.lines = lines
        self.notes = notes
    }
}

/// Fertig aufbereitete Kachel. Enthält nur Texte und Zahlen, damit die Logik testbar bleibt.
public struct DashboardTile: Sendable, Equatable, Identifiable {
    public var id: TileKind
    public var title: String
    public var symbol: String
    public var value: String
    public var detail: String
    /// Fortschritt 0…1, falls ein Balken sinnvoll ist.
    public var progress: Double?
    public var status: TileStatus
    /// Begründung zum Aufklappen, falls vorhanden.
    public var explanation: TileExplanation?

    public init(id: TileKind, title: String, symbol: String, value: String, detail: String, progress: Double? = nil, status: TileStatus, explanation: TileExplanation? = nil) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.value = value
        self.detail = detail
        self.progress = progress
        self.status = status
        self.explanation = explanation
    }
}
