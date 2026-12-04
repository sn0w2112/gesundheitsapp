import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Markenprodukte aus Open Food Facts (offene Datenbank, ODbL). Nur Lesen, ohne Konto.
/// API v2: https://openfoodfacts.github.io/openfoodfacts-server/api/
/// Die Werte stammen von Nutzern (meist von der Packung abfotografiert) – vor dem Speichern als Favorit kurz prüfen.
public struct OpenFoodFactsClient: Sendable {
    public static let attribution = "Produktdaten: Open Food Facts, ODbL"
    /// Open Food Facts verlangt einen eigenen User-Agent je App.
    public static let userAgent = "Gesundheitsapp/0.6 (privat, macOS)"
    static let fields = "code,product_name,product_name_de,brands,nutriments,serving_quantity,serving_size"

    private let transport: HTTPTransport
    private let baseURL: URL

    public init(transport: HTTPTransport = URLSessionTransport(), baseURL: URL = URL(string: "https://world.openfoodfacts.org")!) {
        self.transport = transport
        self.baseURL = baseURL
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case notFound
        case http(Int)
        case invalidResponse

        public var errorDescription: String? {
            switch self {
            case .notFound: return "Produkt nicht in Open Food Facts gefunden."
            case let .http(status): return "Open Food Facts antwortet mit Fehler \(status)."
            case .invalidResponse: return "Unerwartete Antwort von Open Food Facts."
            }
        }
    }

    /// Produkt per Barcode (EAN).
    public func product(barcode: String) async throws -> FoodItem {
        let code = barcode.filter(\.isNumber)
        var components = URLComponents(url: baseURL.appendingPathComponent("api/v2/product/\(code).json"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "fields", value: Self.fields)]
        let data = try await get(components.url!)
        guard let food = try Self.parseProduct(data) else { throw Failure.notFound }
        return food
    }

    /// Textsuche, bevorzugt Produkte aus Deutschland.
    public func search(_ query: String, limit: Int = 20) async throws -> [FoodItem] {
        var components = URLComponents(url: baseURL.appendingPathComponent("cgi/search.pl"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "search_terms", value: query),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: String(limit)),
            URLQueryItem(name: "tagtype_0", value: "countries"),
            URLQueryItem(name: "tag_contains_0", value: "contains"),
            URLQueryItem(name: "tag_0", value: "germany"),
            URLQueryItem(name: "fields", value: Self.fields)
        ]
        return try Self.parseSearch(try await get(components.url!))
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await transport.send(request)
        if response.statusCode == 404 { throw Failure.notFound }
        guard (200..<300).contains(response.statusCode) else { throw Failure.http(response.statusCode) }
        return data
    }

    // MARK: - Auswertung (tolerant, weil Felder oft fehlen)

    static func parseProduct(_ data: Data) throws -> FoodItem? {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.invalidResponse }
        if let status = json["status"] as? Int, status == 0 { return nil }
        guard let product = json["product"] as? [String: Any] else { return nil }
        return food(from: product, fallbackCode: json["code"] as? String)
    }

    static func parseSearch(_ data: Data) throws -> [FoodItem] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.invalidResponse }
        let products = (json["products"] as? [[String: Any]]) ?? []
        return products.compactMap { food(from: $0, fallbackCode: nil) }
    }

    static func food(from product: [String: Any], fallbackCode: String?) -> FoodItem? {
        guard let nutriments = product["nutriments"] as? [String: Any] else { return nil }
        func value(_ key: String) -> Double? {
            if let number = nutriments[key] as? Double { return number }
            if let number = nutriments[key] as? Int { return Double(number) }
            if let text = nutriments[key] as? String { return Double(text.replacingOccurrences(of: ",", with: ".")) }
            return nil
        }
        let kcal = value("energy-kcal_100g") ?? value("energy_100g").map { $0 / 4.184 }
        guard let kcal, let protein = value("proteins_100g") else { return nil }
        let names = [product["product_name_de"], product["product_name"]].compactMap { $0 as? String }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let name = names.first else { return nil }
        let code = (product["code"] as? String) ?? fallbackCode ?? ""
        let brand = (product["brands"] as? String)?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
        var portion: FoodItem.Portion?
        let servingGrams = (product["serving_quantity"] as? Double) ?? (product["serving_quantity"] as? Int).map(Double.init)
            ?? (product["serving_quantity"] as? String).flatMap { Double($0) }
        if let grams = servingGrams, grams > 0 {
            portion = FoodItem.Portion(label: (product["serving_size"] as? String) ?? "1 Portion", grams: grams)
        }
        return FoodItem(name: name, brand: brand, source: .openFoodFacts(barcode: code),
                        per100g: Nutrients(kcal: kcal, proteinG: protein, carbsG: value("carbohydrates_100g"),
                                           fatG: value("fat_100g"), fiberG: value("fiber_100g")),
                        defaultPortion: portion)
    }
}
