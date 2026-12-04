import Foundation

public enum TileStatus: Sendable, Equatable {
    /// Ziel erreicht bzw. im grünen Bereich.
    case good
    /// Knapp daneben oder Hinweis.
    case caution
    /// Deutlich daneben.
    case alert
    /// Keine Bewertung (zu wenig Daten oder Tag noch nicht vorbei).
    case neutral
}

public enum TileKind: String, Sendable, CaseIterable {
    case sleep, hrv, restingHeartRate, steps, trainer, weight, hydration, noJuice, readiness, loadFocus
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

    public init(id: TileKind, title: String, symbol: String, value: String, detail: String, progress: Double? = nil, status: TileStatus) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.value = value
        self.detail = detail
        self.progress = progress
        self.status = status
    }
}
