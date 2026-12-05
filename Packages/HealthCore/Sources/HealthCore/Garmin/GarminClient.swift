import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fehler beim Abruf über die Garmin Personal API. Texte sind für die Anzeige in der App gedacht.
public enum GarminError: Error, Equatable, LocalizedError {
    /// Im Schlüsselbund liegt kein API-Key.
    case missingAPIKey
    /// Garmin lehnt den Key ab (ungültig, widerrufen oder abgelaufen).
    case apiKeyRejected
    /// Zu viele Anfragen.
    case rateLimited
    /// Sonstiger HTTP-Fehler.
    case http(status: Int, path: String)
    /// Antwort war leer oder kein gültiges Format.
    case invalidResponse(path: String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Kein Garmin-API-Key gespeichert."
        case .apiKeyRejected:
            return "Garmin hat den API-Key abgelehnt (ungültig oder abgelaufen). Bitte in Garmin Connect einen neuen Key erzeugen."
        case .rateLimited:
            return "Garmin meldet zu viele Anfragen. Bitte später erneut versuchen."
        case let .http(status, path):
            return "Garmin-Fehler \(status) bei \(path)."
        case let .invalidResponse(path):
            return "Unerwartete Antwort von Garmin bei \(path)."
        }
    }
}

/// Minimale HTTP-Schnittstelle, damit sich der Abruf in Tests ohne Netz prüfen lässt.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Echte Netzwerkanbindung über URLSession.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let http = response as? HTTPURLResponse {
                    continuation.resume(returning: (data ?? Data(), http))
                } else {
                    continuation.resume(throwing: GarminError.invalidResponse(path: request.url?.path ?? "?"))
                }
            }
            task.resume()
        }
    }
}

/// Zugang zur Garmin Connect Personal API (nur Abruf).
///
/// Ablauf laut Garmin (Personal API FAQ, Stand 12/2026): Der persönliche API-Key wird gegen ein
/// Zugriffstoken (JWT, 24 h gültig, kein Refresh-Token) getauscht. Datenabrufe laufen mit
/// `Authorization: Bearer <Token>`. Der Key selbst wird nur für den Tausch verwendet und nie gespeichert,
/// außer im Schlüsselbund durch die App. Das Token bleibt nur im Arbeitsspeicher.
public actor GarminClient {
    public static let defaultBaseURL = URL(string: "https://personal.connectapi.garmin.com")!
    static let tokenPath = "/personalapitoken-service/personal-api/personal-api-key/token"
    /// Token erneuern, wenn es in weniger als einer Stunde abläuft (wie Garmins Python-Client).
    static let refreshMargin: TimeInterval = 3600

    private let baseURL: URL
    private let apiKey: @Sendable () throws -> String?
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private var token: (value: String, expiresAt: Date)?
    /// Laufender Token-Tausch. Viele parallele Abrufe (z. B. 28-Tage-Abschnitte beim Start) teilen sich
    /// diesen einen Tausch, damit der Key nur einmal aus dem Schlüsselbund gelesen wird.
    private var pendingToken: Task<String, Error>?

    /// - Parameter apiKey: Liefert den Key bei Bedarf (in der App: aus dem Schlüsselbund).
    public init(
        apiKey: @escaping @Sendable () throws -> String?,
        transport: any HTTPTransport = URLSessionTransport(),
        baseURL: URL = GarminClient.defaultBaseURL,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.apiKey = apiKey
        self.transport = transport
        self.baseURL = baseURL
        self.now = now
    }

    /// Prüft, ob der gespeicherte Key funktioniert (holt ein neues Token).
    public func verifyAccess() async throws {
        _ = try await accessToken(forceRefresh: true)
    }

    /// GET-Abruf eines Pfads (inkl. Query), z. B. `/hrv-service/hrv/daily/2026-12-01/2026-12-04`.
    /// Bei 401 wird einmal ein neues Token geholt und erneut versucht.
    public func get(_ pathAndQuery: String) async throws -> Data {
        try await get(pathAndQuery, retryOnUnauthorized: true)
    }

    private func get(_ pathAndQuery: String, retryOnUnauthorized: Bool) async throws -> Data {
        let token = try await accessToken(forceRefresh: false)
        guard let url = URL(string: baseURL.absoluteString + pathAndQuery) else {
            throw GarminError.invalidResponse(path: pathAndQuery)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300:
            return data
        case 401 where retryOnUnauthorized:
            self.token = nil
            return try await get(pathAndQuery, retryOnUnauthorized: false)
        case 401, 403:
            throw GarminError.apiKeyRejected
        case 429:
            throw GarminError.rateLimited
        default:
            throw GarminError.http(status: response.statusCode, path: Self.pathOnly(pathAndQuery))
        }
    }

    func accessToken(forceRefresh: Bool) async throws -> String {
        if !forceRefresh, let token, token.expiresAt.timeIntervalSince(now()) > Self.refreshMargin {
            return token.value
        }
        if let pendingToken {
            return try await pendingToken.value
        }
        let task = Task { try await self.fetchToken() }
        pendingToken = task
        defer { pendingToken = nil }
        return try await task.value
    }

    private func fetchToken() async throws -> String {
        guard let key = try apiKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw GarminError.missingAPIKey
        }
        var request = URLRequest(url: baseURL.appendingPathComponent(String(Self.tokenPath.dropFirst())))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("ApiKey \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300: break
        case 400, 401, 403: throw GarminError.apiKeyRejected
        case 429: throw GarminError.rateLimited
        default: throw GarminError.http(status: response.statusCode, path: Self.tokenPath)
        }
        let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw GarminError.invalidResponse(path: Self.tokenPath) }
        // Laut Garmin 24 h gültig; ohne lesbares `exp` vorsichtshalber 23 h annehmen.
        let expiresAt = Self.jwtExpiration(value) ?? now().addingTimeInterval(23 * 3600)
        token = (value, expiresAt)
        return value
    }

    /// Liest den `exp`-Claim (Sekunden seit 1970) aus einem JWT, ohne die Signatur zu prüfen.
    static func jwtExpiration(_ jwt: String) -> Date? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = GarminJSON.double(object["exp"]) else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    static func pathOnly(_ pathAndQuery: String) -> String {
        String(pathAndQuery.split(separator: "?", maxSplits: 1).first ?? "")
    }
}
