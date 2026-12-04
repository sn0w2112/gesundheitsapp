import Foundation

/// Datenquelle Garmin Connect Personal API (nur Abruf, Fenix 7X Pro Solar).
///
/// Holt je Abruf die nötigen Tage aus mehreren Endpunkten. Fällt ein Endpunkt aus, bleiben nur
/// dessen Kacheln leer und es gibt einen Hinweis; nur wenn alles scheitert, gilt der Abruf als Fehler.
/// Trainingsbereitschaft und Belastungsfokus liefert die Personal API nicht: Die App berechnet dafür
/// eine eigene Tagesampel und einen eigenen Belastungsfokus aus Journal und Session-RPE (Schritt 4).
public actor GarminDataSource: HealthDataSource {
    public nonisolated let name = "Garmin"

    /// Pfade laut Garmins Referenz-Client (github.com/garmin/connect-personal-api-python, README).
    public enum Endpoint: String, CaseIterable, Sendable {
        case steps, hydration, stress, weight, sleep, hrv, dailySummaries, activities

        public var displayName: String {
            switch self {
            case .steps: return "Schritte"
            case .hydration: return "Trinkmenge"
            case .stress: return "Stress"
            case .weight: return "Gewicht"
            case .sleep: return "Schlaf"
            case .hrv: return "HRV"
            case .dailySummaries: return "Ruhepuls"
            case .activities: return "Aktivitäten"
            }
        }

        public func path(from start: String, to end: String) -> String {
            switch self {
            case .steps: return "/usersummary-service/stats/steps/daily/\(start)/\(end)"
            case .hydration: return "/usersummary-service/stats/hydration/daily/\(start)/\(end)"
            case .stress: return "/usersummary-service/stats/stress/daily/\(start)/\(end)"
            case .weight: return "/weight-service/weight/range/\(start)/\(end)?includeAll=true"
            case .sleep: return "/sleep-service/sleep/dailySleepSummariesByDate?startDate=\(start)&endDate=\(end)"
            case .hrv: return "/hrv-service/hrv/daily/\(start)/\(end)"
            case .dailySummaries: return "/usersummary-service/v2/dailysummaries?startDate=\(start)&endDate=\(end)"
            case .activities: return "/activitylist-service/activities/search/activities?start=0&limit=200&startDate=\(start)&endDate=\(end)"
            }
        }

        static func dailySleep(_ day: String) -> String { "/sleep-service/sleep/dailySleep?date=\(day)" }
        static func dailyHeartRate(_ day: String) -> String { "/wellness-service/wellness/dailyHeartRate?date=\(day)" }
    }

    private let client: GarminClient
    private let calendar: Calendar
    private var lastNotes: [String] = []

    public init(client: GarminClient, calendar: Calendar = .germanWeek) {
        self.client = client
        self.calendar = calendar
    }

    public func notes() async -> [String] { lastNotes }

    /// Längster Zeitraum je Anfrage. Längere Abrufe (Tagesampel braucht ~90 Tage) werden in Abschnitte geteilt,
    /// weil Garmin bei einzelnen Endpunkten nur begrenzte Zeiträume pro Anfrage annimmt.
    public static let maximumDaysPerRequest = 28

    public func dailyMetrics(from start: Date, to end: Date) async throws -> [DailyMetrics] {
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        // Abschnitte vom jüngsten Tag rückwärts, damit der aktuelle Abschnitt immer vollständig ist.
        var chunks: [(Date, Date)] = []
        var chunkEnd = last
        while chunkEnd >= first {
            let candidate = calendar.date(byAdding: .day, value: -(Self.maximumDaysPerRequest - 1), to: chunkEnd) ?? first
            let chunkStart = max(candidate, first)
            chunks.append((chunkStart, chunkEnd))
            guard let next = calendar.date(byAdding: .day, value: -1, to: chunkStart) else { break }
            chunkEnd = next
        }

        var metrics: [DailyMetrics] = []
        var notes: [String] = []
        for (index, chunk) in chunks.enumerated() {
            do {
                metrics += try await dailyMetricsChunk(from: chunk.0, to: chunk.1, fillRecentGaps: index == 0)
                // Hinweise aus älteren Abschnitten nicht doppelt anzeigen.
                if index == 0 { notes += lastNotes }
            } catch {
                // Der jüngste Abschnitt muss klappen, ältere ergänzen nur den Verlauf.
                if index == 0 { throw error }
                notes.append("Verlauf vor dem \(GarminJSON.dayString(from: chunk.1, calendar: calendar)) unvollständig: \(error.localizedDescription)")
                break
            }
        }
        lastNotes = notes
        return metrics.sorted { $0.date < $1.date }
    }

    private func dailyMetricsChunk(from start: Date, to end: Date, fillRecentGaps: Bool) async throws -> [DailyMetrics] {
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        let s = GarminJSON.dayString(from: first, calendar: calendar)
        let e = GarminJSON.dayString(from: last, calendar: calendar)

        async let steps = fetch(.steps, s, e)
        async let hydration = fetch(.hydration, s, e)
        async let stress = fetch(.stress, s, e)
        async let weight = fetch(.weight, s, e)
        async let sleep = fetch(.sleep, s, e)
        async let hrv = fetch(.hrv, s, e)
        async let summaries = fetch(.dailySummaries, s, e)
        let results: [Endpoint: Result<Any, Error>] = [
            .steps: await steps, .hydration: await hydration, .stress: await stress, .weight: await weight,
            .sleep: await sleep, .hrv: await hrv, .dailySummaries: await summaries
        ]

        var notes: [String] = []
        var failures: [Error] = []
        func json(_ endpoint: Endpoint) -> Any? {
            switch results[endpoint] {
            case .success(let value): return value
            case .failure(let error):
                failures.append(error)
                notes.append("\(endpoint.displayName): \(error.localizedDescription)")
                return nil
            case nil: return nil
            }
        }

        let stepsJSON = json(.steps), hydrationJSON = json(.hydration), stressJSON = json(.stress)
        let weightJSON = json(.weight), sleepJSON = json(.sleep), hrvJSON = json(.hrv), summaryJSON = json(.dailySummaries)

        // Alles gescheitert → echter Fehler (z. B. Key abgelaufen, kein Netz).
        if failures.count == results.count, let firstError = failures.first {
            lastNotes = notes
            throw firstError
        }

        let F = GarminMapping.Field.self
        var stepsByDay = stepsJSON.map { GarminMapping.dailyNumbers($0, keys: F.steps) } ?? [:]
        let hydrationByDay = hydrationJSON.map(GarminMapping.hydrationMl) ?? [:]
        var stressByDay = stressJSON.map { GarminMapping.dailyNumbers($0, keys: F.stress) } ?? [:]
        let weightByDay = weightJSON.map(GarminMapping.weightKg) ?? [:]
        var sleepByDay = sleepJSON.map { GarminMapping.dailyNumbers($0, keys: F.sleepSeconds) } ?? [:]
        var hrvByDay = hrvJSON.map(GarminMapping.hrv) ?? [:]
        var restingByDay = summaryJSON.map { GarminMapping.dailyNumbers($0, keys: F.restingHeartRate) } ?? [:]

        // Ergänzungen aus anderen Antworten, falls ein Wert fehlt.
        if let summaryJSON {
            for (day, value) in GarminMapping.dailyNumbers(summaryJSON, keys: F.steps) where stepsByDay[day] == nil { stepsByDay[day] = value }
            for (day, value) in GarminMapping.dailyNumbers(summaryJSON, keys: F.stress) where stressByDay[day] == nil { stressByDay[day] = value }
        }
        if let sleepJSON {
            for (day, value) in GarminMapping.dailyNumbers(sleepJSON, keys: F.restingHeartRate) where restingByDay[day] == nil { restingByDay[day] = value }
            for (day, value) in GarminMapping.hrv(sleepJSON) where hrvByDay[day] == nil { hrvByDay[day] = value }
        }

        let allDays = dayList(from: first, to: last)

        // Schlaf und Ruhepuls: fehlende Tage der letzten 8 Tage einzeln nachholen (für Basiswerte genügt das).
        let recent = fillRecentGaps ? Array(allDays.suffix(8)) : []
        for day in recent where sleepByDay[day] == nil && sleepJSON != nil {
            if let data = try? await client.get(Endpoint.dailySleep(day)), let json = try? GarminJSON.parse(data) {
                if let value = GarminMapping.dailyNumbers(json, keys: F.sleepSeconds)[day] ?? GarminJSON.datedRecords(in: json).first.flatMap({ GarminJSON.number(in: $0.record, keys: F.sleepSeconds) }) {
                    sleepByDay[day] = value
                }
                if restingByDay[day] == nil, let rhr = GarminJSON.number(in: (json as? [String: Any]) ?? [:], keys: F.restingHeartRate, maxDepth: 1) {
                    restingByDay[day] = rhr
                }
            }
        }
        for day in recent where restingByDay[day] == nil {
            if let data = try? await client.get(Endpoint.dailyHeartRate(day)), let json = try? GarminJSON.parse(data),
               let dict = json as? [String: Any], let rhr = GarminJSON.number(in: dict, keys: F.restingHeartRate, maxDepth: 1) {
                restingByDay[day] = rhr
            }
        }

        // Endpunkte ohne Fehler, aber ohne verwertbare Werte melden (Hinweis für die Format-Prüfung).
        let checks: [(Endpoint, Bool, Bool)] = [
            (.steps, stepsJSON != nil, stepsByDay.isEmpty),
            (.hydration, hydrationJSON != nil, hydrationByDay.isEmpty),
            (.weight, weightJSON != nil, weightByDay.isEmpty),
            (.sleep, sleepJSON != nil, sleepByDay.isEmpty),
            (.hrv, hrvJSON != nil, hrvByDay.isEmpty),
            (.dailySummaries, true, restingByDay.isEmpty)
        ]
        for (endpoint, ok, empty) in checks where ok && empty {
            notes.append("\(endpoint.displayName): keine Werte im Zeitraum")
        }
        lastNotes = notes

        return allDays.compactMap { day in
            guard let date = GarminJSON.date(fromDay: day, calendar: calendar) else { return nil }
            return DailyMetrics(
                date: date,
                sleepSeconds: sleepByDay[day].map { Int($0.rounded()) },
                hrvOvernightMs: hrvByDay[day]?.ms,
                hrvStatus: hrvByDay[day]?.status,
                restingHeartRate: restingByDay[day].flatMap { $0 > 0 ? Int($0.rounded()) : nil },
                steps: stepsByDay[day].map { Int($0.rounded()) },
                weightKg: weightByDay[day],
                hydrationMl: hydrationByDay[day],
                trainingReadiness: nil,
                stressAverage: stressByDay[day].map { Int($0.rounded()) }
            )
        }
    }

    public func activities(from start: Date, to end: Date) async throws -> [Activity] {
        let s = GarminJSON.dayString(from: calendar.startOfDay(for: start), calendar: calendar)
        let e = GarminJSON.dayString(from: calendar.startOfDay(for: end), calendar: calendar)
        let data = try await client.get(Endpoint.activities.path(from: s, to: e))
        let json = try GarminJSON.parse(data)
        return GarminMapping.activities(json, calendar: calendar)
            .filter { $0.start >= start && $0.start <= end }
            .sorted { $0.start < $1.start }
    }

    /// Personal API liefert keinen Belastungsfokus → eigene Berechnung (`IntensityDistribution`).
    public func loadFocus(on day: Date) async throws -> LoadFocus? { nil }

    /// Rohantworten aller Endpunkte für einen kurzen Zeitraum (Diagnose: Formate prüfen).
    /// Enthält Gesundheitsdaten – die App speichert sie nur lokal.
    public func rawResponses(from start: Date, to end: Date) async -> [(name: String, result: Result<Data, Error>)] {
        let s = GarminJSON.dayString(from: calendar.startOfDay(for: start), calendar: calendar)
        let e = GarminJSON.dayString(from: calendar.startOfDay(for: end), calendar: calendar)
        var output: [(String, Result<Data, Error>)] = []
        for endpoint in Endpoint.allCases {
            output.append((endpoint.rawValue, await capture { try await self.client.get(endpoint.path(from: s, to: e)) }))
        }
        output.append(("dailySleep", await capture { try await self.client.get(Endpoint.dailySleep(e)) }))
        output.append(("dailyHeartRate", await capture { try await self.client.get(Endpoint.dailyHeartRate(e)) }))
        return output
    }

    // MARK: - Hilfen

    private func capture(_ work: () async throws -> Data) async -> Result<Data, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private func fetch(_ endpoint: Endpoint, _ start: String, _ end: String) async -> Result<Any, Error> {
        do {
            let data = try await client.get(endpoint.path(from: start, to: end))
            if data.isEmpty { return .success([Any]()) }
            return .success(try GarminJSON.parse(data))
        } catch {
            return .failure(error)
        }
    }

    private func dayList(from first: Date, to last: Date) -> [String] {
        var days: [String] = []
        var current = first
        while current <= last {
            days.append(GarminJSON.dayString(from: current, calendar: calendar))
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return days
    }
}
