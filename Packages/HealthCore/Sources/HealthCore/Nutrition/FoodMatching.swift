import Foundation

/// Ordnet Zutatennamen (z. B. aus dem Rezeptimport) einem Lebensmittel mit Nährwerten zu.
/// Umsetzung über den lokalen BLS 4.0 (`BLSDatabase`); ein mitgegebener BLS-Code hat Vorrang vor dem Namen.
public protocol FoodMatching: Sendable {
    /// Lebensmittel zu einem BLS-Code, falls vorhanden.
    func food(blsCode: String) -> FoodItem?
    /// Bester Treffer für einen Zutatennamen, z. B. „Haferflocken“ oder „Hähnchenbrust, roh“.
    func match(name: String) -> FoodItem?
    /// Mehrere Treffer zur Auswahl, bestes zuerst.
    func search(_ query: String, limit: Int) -> [FoodItem]
}

public extension FoodMatching {
    /// Code zuerst, sonst Name.
    func resolve(name: String, blsCode: String?) -> FoodItem? {
        if let blsCode, let food = food(blsCode: blsCode) { return food }
        return match(name: name)
    }
}
