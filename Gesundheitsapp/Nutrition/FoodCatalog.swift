import Foundation
import HealthCore

/// Lädt die mitgelieferte BLS-Tabelle einmal beim ersten Zugriff.
enum FoodCatalog {
    static let bls: BLSDatabase? = {
        guard let url = Bundle.main.url(forResource: "bls40", withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let database = BLSDatabase(csv: text)
        return database.foods.isEmpty ? nil : database
    }()

    static let openFoodFacts = OpenFoodFactsClient()
}
