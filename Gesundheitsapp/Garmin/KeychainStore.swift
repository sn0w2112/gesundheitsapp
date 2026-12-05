import Foundation
import Security

/// Speichert ein Geheimnis (hier: den Garmin-API-Key) im Schlüsselbund des Geräts.
/// Der Key verlässt den Schlüsselbund nur für den Token-Tausch mit Garmin und wird nie angezeigt.
///
/// macOS fragt bei jedem Lesen des Geheimnisses nach dem Passwort, solange die App nicht dauerhaft
/// erlaubt ist. Deshalb wird es höchstens einmal pro App-Start gelesen und danach im Arbeitsspeicher
/// gehalten. Die Prüfung „ist ein Key da?“ liest nur die Attribute und löst keine Abfrage aus.
struct KeychainStore: Sendable {
    let service: String
    let account: String

    static let garminAPIKey = KeychainStore(service: "Gesundheitsapp – Garmin Personal API", account: "personal-api-key")

    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            let text = SecCopyErrorMessageString(status, nil) as String? ?? "Code \(status)"
            return "Schlüsselbund: \(text)"
        }
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// Geheimnisse, die in diesem App-Lauf schon gelesen wurden (nur im Arbeitsspeicher).
    private static let cache = SecretCache()
    private var cacheKey: String { service + "\u{1F}" + account }

    /// Ob ein Eintrag existiert – ohne das Geheimnis zu lesen, also ohne Passwortabfrage.
    var hasValue: Bool {
        if Self.cache.value(for: cacheKey) != nil { return true }
        var q = query
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess
    }

    func read() throws -> String? {
        try Self.cache.value(for: cacheKey, orLoad: readFromKeychain)
    }

    private func readFromKeychain() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(status: status) }
        guard let data = item as? Data else { return nil }
        let value = String(decoding: data, as: UTF8.self)
        return value.isEmpty ? nil : value
    }

    func save(_ value: String) throws {
        let data = Data(value.utf8)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw Failure(status: update) }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
        Self.cache.set(value, for: cacheKey)
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
        Self.cache.set(nil, for: cacheKey)
    }
}

/// Threadsicherer Zwischenspeicher. Das Laden läuft unter der Sperre, damit gleichzeitige Aufrufe
/// nicht mehrere Passwortabfragen auslösen.
private final class SecretCache: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func value(for key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    func value(for key: String, orLoad load: () throws -> String?) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        if let cached = values[key] { return cached }
        let loaded = try load()
        if let loaded { values[key] = loaded }
        return loaded
    }

    func set(_ value: String?, for key: String) {
        lock.lock(); defer { lock.unlock() }
        values[key] = value
    }
}
