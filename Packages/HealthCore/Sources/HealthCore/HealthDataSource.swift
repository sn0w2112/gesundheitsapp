import Foundation

/// Gemeinsame Schnittstelle aller Datenquellen (Testdaten, später Garmin Personal API).
/// Das Dashboard kennt nur dieses Protokoll, dadurch ist die Quelle austauschbar.
public protocol HealthDataSource: Sendable {
    /// Anzeigename der Quelle, z. B. „Testdaten“ oder „Garmin“.
    var name: String { get }
    /// Tageswerte für alle Tage zwischen `start` und `end` (jeweils einschließlich).
    func dailyMetrics(from start: Date, to end: Date) async throws -> [DailyMetrics]
    /// Aktivitäten, die zwischen `start` und `end` begonnen haben.
    func activities(from start: Date, to end: Date) async throws -> [Activity]
    /// Belastungsfokus, wie er an diesem Tag angezeigt wurde.
    func loadFocus(on day: Date) async throws -> LoadFocus?
    /// Hinweise zum letzten Abruf, z. B. „Trinkmenge: keine Werte im Zeitraum“.
    func notes() async -> [String]
}

public extension HealthDataSource {
    func notes() async -> [String] { [] }
}
