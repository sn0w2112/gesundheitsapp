import Foundation
import HealthCore

/// Wählt die Datenquelle: Garmin, sobald ein API-Key im Schlüsselbund liegt, sonst Testdaten.
enum DataSourceFactory {
    static func makeGarmin() -> GarminDataSource {
        let keychain = KeychainStore.garminAPIKey
        let client = GarminClient(apiKey: { try keychain.read() })
        return GarminDataSource(client: client)
    }

    static func makeCurrent() -> any HealthDataSource {
        KeychainStore.garminAPIKey.hasValue ? makeGarmin() : TestDataSource()
    }
}
