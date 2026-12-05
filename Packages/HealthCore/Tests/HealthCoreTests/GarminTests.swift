import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import HealthCore

/// Antwortet je nach Pfad mit festen Daten und protokolliert alle Anfragen.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private var tokenCalls = 0
    var tokenStatus = 200
    var tokenBody = "header.eyJleHAiOjQxMDI0NDQ4MDB9.sig" // exp = 01.01.2100
    /// Pfad-Präfix → (Status, JSON-Text). Erster passender Eintrag gewinnt.
    var routes: [(String, Int, String)] = []
    /// Anzahl der Antworten mit 401, bevor Daten kommen.
    var unauthorizedResponses = 0
    /// Künstliche Wartezeit je Anfrage, damit parallele Abrufe sich wirklich überlappen.
    var delayNanoseconds: UInt64 = 0

    var requests: [URLRequest] { locked { _requests } }
    var tokenRequestCount: Int { locked { tokenCalls } }

    /// Synchron, damit NSLock nicht aus einem async-Kontext aufgerufen wird (Swift 6).
    private func locked<T>(_ work: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if delayNanoseconds > 0 { try await Task.sleep(nanoseconds: delayNanoseconds) }
        let (status, body) = respond(to: request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    private func respond(to request: URLRequest) -> (Int, String) {
        lock.lock()
        defer { lock.unlock() }
        _requests.append(request)
        let url = request.url!
        let pathAndQuery = url.path + (url.query.map { "?" + $0 } ?? "")
        var status = 404
        var body = ""
        if url.path.hasSuffix("/token") {
            tokenCalls += 1
            status = tokenStatus
            body = tokenBody
        } else if unauthorizedResponses > 0 {
            unauthorizedResponses -= 1
            status = 401
        } else if let route = routes.first(where: { pathAndQuery.hasPrefix($0.0) }) {
            status = route.1
            body = route.2
        }
        return (status, body)
    }
}

final class GarminClientTests: XCTestCase {
    func testTokenExchangeUsesApiKeyHeaderAndBearerForData() async throws {
        let transport = StubTransport()
        transport.routes = [("/usersummary-service", 200, "[]")]
        let client = GarminClient(apiKey: { "  geheim\n" }, transport: transport)
        _ = try await client.get("/usersummary-service/stats/steps/daily/2026-12-01/2026-12-04")

        let requests = transport.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].httpMethod, "POST")
        XCTAssertEqual(requests[0].url?.absoluteString, "https://personal.connectapi.garmin.com/personalapitoken-service/personal-api/personal-api-key/token")
        XCTAssertEqual(requests[0].value(forHTTPHeaderField: "Authorization"), "ApiKey geheim")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer \(transport.tokenBody)")
        XCTAssertEqual(requests[1].url?.absoluteString, "https://personal.connectapi.garmin.com/usersummary-service/stats/steps/daily/2026-12-01/2026-12-04")
    }

    func testTokenIsReusedUntilShortlyBeforeExpiry() async throws {
        let transport = StubTransport()
        transport.routes = [("/x", 200, "{}")]
        let client = GarminClient(apiKey: { "k" }, transport: transport)
        _ = try await client.get("/x")
        _ = try await client.get("/x")
        XCTAssertEqual(transport.tokenRequestCount, 1)
    }

    /// Beim App-Start laufen viele Abrufe parallel. Sie dürfen den Key nur einmal lesen
    /// (jedes Lesen kann unter macOS eine Schlüsselbund-Abfrage auslösen).
    func testParallelRequestsShareOneTokenExchangeAndOneKeyRead() async throws {
        let transport = StubTransport()
        transport.routes = [("/x", 200, "{}")]
        transport.delayNanoseconds = 50_000_000
        let reads = KeyReadCounter()
        let client = GarminClient(apiKey: { reads.increment(); return "k" }, transport: transport)
        try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<10 { group.addTask { try await client.get("/x") } }
            for try await _ in group {}
        }
        XCTAssertEqual(transport.tokenRequestCount, 1)
        XCTAssertEqual(reads.count, 1)
    }

    func testExpiringTokenIsRenewed() async throws {
        let transport = StubTransport()
        transport.tokenBody = "a.eyJleHAiOjE3OTk5OTk5OTl9.c" // exp 1799999999
        transport.routes = [("/x", 200, "{}")]
        // 30 Minuten vor Ablauf → jedes Mal neues Token.
        let client = GarminClient(apiKey: { "k" }, transport: transport, now: { Date(timeIntervalSince1970: 1_799_998_199) })
        _ = try await client.get("/x")
        _ = try await client.get("/x")
        XCTAssertEqual(transport.tokenRequestCount, 2)
    }

    func testUnauthorizedRetriesOnceWithNewToken() async throws {
        let transport = StubTransport()
        transport.routes = [("/x", 200, "{}")]
        transport.unauthorizedResponses = 1
        let client = GarminClient(apiKey: { "k" }, transport: transport)
        _ = try await client.get("/x")
        XCTAssertEqual(transport.tokenRequestCount, 2)
    }

    func testRejectedKeyAndMissingKey() async {
        let transport = StubTransport()
        transport.tokenStatus = 401
        do {
            try await GarminClient(apiKey: { "k" }, transport: transport).verifyAccess()
            XCTFail("Fehler erwartet")
        } catch {
            XCTAssertEqual(error as? GarminError, .apiKeyRejected)
        }
        do {
            try await GarminClient(apiKey: { nil }, transport: transport).verifyAccess()
            XCTFail("Fehler erwartet")
        } catch {
            XCTAssertEqual(error as? GarminError, .missingAPIKey)
        }
    }

    func testJWTExpiration() {
        XCTAssertEqual(GarminClient.jwtExpiration("h.eyJleHAiOjQxMDI0NDQ4MDB9.s"), Date(timeIntervalSince1970: 4_102_444_800))
        XCTAssertNil(GarminClient.jwtExpiration("kein-jwt"))
    }

    func testErrorMessagesAreGerman() {
        XCTAssertTrue(GarminError.apiKeyRejected.localizedDescription.contains("neuen Key"))
    }
}

final class GarminMappingTests: XCTestCase {
    private func json(_ text: String) -> Any { try! GarminJSON.parse(Data(text.utf8)) }

    func testSteps() {
        let steps = GarminMapping.dailyNumbers(json("""
        [{"calendarDate":"2026-12-03","totalSteps":9123,"stepGoal":8000},
         {"calendarDate":"2026-12-04","totalSteps":2500}]
        """), keys: GarminMapping.Field.steps)
        XCTAssertEqual(steps, ["2026-12-03": 9123, "2026-12-04": 2500])
    }

    func testDailySummariesV2Nested() {
        let data = json("""
        {"data":[{"calendarDate":"2026-12-04","movement":{"steps":123},"heartRate":{"restingValue":51,"maxValue":160}}]}
        """)
        XCTAssertEqual(GarminMapping.dailyNumbers(data, keys: GarminMapping.Field.steps), ["2026-12-04": 123])
        XCTAssertEqual(GarminMapping.dailyNumbers(data, keys: GarminMapping.Field.restingHeartRate), ["2026-12-04": 51])
    }

    func testWeightInGramsAndKilograms() {
        let grams = json("""
        {"dailyWeightSummaries":[
          {"summaryDate":"2026-12-04","numOfWeightEntries":1,"latestWeight":{"calendarDate":"2026-12-04","weight":94680.0,"bmi":null}},
          {"summaryDate":"2026-12-02","latestWeight":{"weight":null}}],
         "totalAverage":{"weight":94800.0}}
        """)
        XCTAssertEqual(GarminMapping.weightKg(grams), ["2026-12-04": 94.7])
        let kilograms = json("""
        [{"calendarDate":"2026-12-03","weight":95.04}]
        """)
        XCTAssertEqual(GarminMapping.weightKg(kilograms), ["2026-12-03": 95.0])
    }

    func testHydration() {
        let data = json("""
        [{"calendarDate":"2026-12-04","value":1750.0,"goal":2500.0},{"calendarDate":"2026-12-03","value":2.2}]
        """)
        XCTAssertEqual(GarminMapping.hydrationMl(data), ["2026-12-04": 1750, "2026-12-03": 2200])
    }

    func testStressNestedValues() {
        let data = json("""
        [{"calendarDate":"2026-12-04","values":{"highStressDuration":1200,"overallStressLevel":28}}]
        """)
        XCTAssertEqual(GarminMapping.dailyNumbers(data, keys: GarminMapping.Field.stress), ["2026-12-04": 28])
    }

    func testHRVSummaries() {
        let data = json("""
        {"hrvSummaries":[
          {"calendarDate":"2026-12-04","weeklyAvg":48,"lastNightAvg":52,"status":"BALANCED","baseline":{"lowUpper":44,"balancedLow":46}},
          {"calendarDate":"2026-12-03","weeklyAvg":47,"lastNightAvg":null,"status":"UNBALANCED"}]}
        """)
        let hrv = GarminMapping.hrv(data)
        XCTAssertEqual(hrv["2026-12-04"]?.ms, 52)
        XCTAssertEqual(hrv["2026-12-04"]?.status, .balanced)
        XCTAssertNil(hrv["2026-12-03"]?.ms)
        XCTAssertEqual(hrv["2026-12-03"]?.status, .unbalanced)
    }

    func testSleepWithNestedDTO() {
        let data = json("""
        [{"calendarDate":"2026-12-04","dailySleepDTO":{"sleepTimeSeconds":26400,"deepSleepSeconds":5000}}]
        """)
        XCTAssertEqual(GarminMapping.dailyNumbers(data, keys: GarminMapping.Field.sleepSeconds), ["2026-12-04": 26400])
    }

    func testActivities() {
        let data = json("""
        [{"activityId":17000000001,"activityName":"Rolle GA1","startTimeLocal":"2026-12-02 18:30:00","duration":3612.5,
          "activityType":{"typeKey":"indoor_cycling"},"eventType":{"typeKey":"uncategorized"}},
         {"activityId":17000000002,"startTimeLocal":"2026-12-03 07:45:00","duration":2100,
          "activityType":{"typeKey":"cycling"},"eventType":{"typeKey":"transportation"}},
         {"activityId":17000000003,"startTimeLocal":"2026-12-03T17:00:00.0","duration":1800,"activityType":{"typeKey":"strength_training"}}]
        """)
        let activities = GarminMapping.activities(data, calendar: berlin)
        XCTAssertEqual(activities.map(\.type), [.indoorCycling, .commuteCycling, .strength])
        XCTAssertEqual(activities[0].id, "17000000001")
        XCTAssertEqual(activities[0].durationMinutes, 60)
        XCTAssertEqual(activities[0].start, day(2026, 12, 2, hour: 18).addingTimeInterval(30 * 60))
        XCTAssertEqual(activities[2].start, day(2026, 12, 3, hour: 17))
    }

    func testActivityTypeMapping() {
        XCTAssertEqual(GarminMapping.activityType(typeKey: "virtual_ride"), .indoorCycling)
        XCTAssertEqual(GarminMapping.activityType(typeKey: "gravel_cycling"), .gravelCycling)
        XCTAssertEqual(GarminMapping.activityType(typeKey: "road_biking"), .roadCycling)
        XCTAssertEqual(GarminMapping.activityType(typeKey: "track_running"), .trackRunning)
        XCTAssertEqual(GarminMapping.activityType(typeKey: "treadmill_running"), .running)
        XCTAssertEqual(GarminMapping.activityType(typeKey: "lap_swimming"), .swimming)
        XCTAssertEqual(GarminMapping.activityType(typeKey: "hiking"), .other)
        XCTAssertEqual(GarminMapping.activityType(typeKey: nil), .other)
    }

    func testDayStrings() {
        XCTAssertEqual(GarminJSON.dayString(from: day(2026, 1, 5), calendar: berlin), "2026-01-05")
        XCTAssertEqual(GarminJSON.date(fromDay: "2026-01-05", calendar: berlin), day(2026, 1, 5))
    }
}

final class GarminDataSourceTests: XCTestCase {
    private func source(_ transport: StubTransport) -> GarminDataSource {
        GarminDataSource(client: GarminClient(apiKey: { "k" }, transport: transport), calendar: berlin)
    }

    private func fullTransport() -> StubTransport {
        let t = StubTransport()
        t.routes = [
            ("/usersummary-service/stats/steps/daily/", 200, #"[{"calendarDate":"2026-12-03","totalSteps":9000},{"calendarDate":"2026-12-04","totalSteps":3000}]"#),
            ("/usersummary-service/stats/hydration/daily/", 200, #"[{"calendarDate":"2026-12-04","value":1250}]"#),
            ("/usersummary-service/stats/stress/daily/", 200, #"[{"calendarDate":"2026-12-04","values":{"overallStressLevel":31}}]"#),
            ("/weight-service/weight/range/", 200, #"{"dailyWeightSummaries":[{"summaryDate":"2026-12-04","latestWeight":{"weight":94600}}]}"#),
            ("/sleep-service/sleep/dailySleepSummariesByDate", 200, #"[{"calendarDate":"2026-12-04","sleepTimeSeconds":27000,"restingHeartRate":50}]"#),
            ("/hrv-service/hrv/daily/", 200, #"{"hrvSummaries":[{"calendarDate":"2026-12-04","lastNightAvg":49,"status":"BALANCED"}]}"#),
            ("/usersummary-service/v2/dailysummaries", 200, #"{"data":[{"calendarDate":"2026-12-03","heartRate":{"restingValue":52}}]}"#),
            ("/sleep-service/sleep/dailySleep", 200, "{}"),
            ("/wellness-service/wellness/dailyHeartRate", 200, "{}"),
            ("/activitylist-service/", 200, #"[{"activityId":1,"startTimeLocal":"2026-12-02 18:00:00","duration":3600,"activityType":{"typeKey":"indoor_cycling"}}]"#)
        ]
        return t
    }

    func testCombinesEndpointsIntoDailyMetrics() async throws {
        let transport = fullTransport()
        let source = source(transport)
        let days = try await source.dailyMetrics(from: day(2026, 12, 3), to: day(2026, 12, 4, hour: 20))
        XCTAssertEqual(days.count, 2)
        let today = try XCTUnwrap(days.last)
        XCTAssertEqual(today.date, day(2026, 12, 4))
        XCTAssertEqual(today.steps, 3000)
        XCTAssertEqual(today.hydrationMl, 1250)
        XCTAssertEqual(today.stressAverage, 31)
        XCTAssertEqual(today.weightKg, 94.6)
        XCTAssertEqual(today.sleepSeconds, 27000)
        XCTAssertEqual(today.restingHeartRate, 50) // aus Schlafantwort ergänzt
        XCTAssertEqual(today.hrvOvernightMs, 49)
        XCTAssertEqual(today.hrvStatus, .balanced)
        XCTAssertNil(today.trainingReadiness)
        XCTAssertEqual(days.first?.restingHeartRate, 52) // aus Tageszusammenfassung
        let loadFocus = try await source.loadFocus(on: day(2026, 12, 4))
        XCTAssertNil(loadFocus)

        let activities = try await source.activities(from: day(2026, 11, 20), to: day(2026, 12, 4, hour: 20))
        XCTAssertEqual(activities.map(\.type), [.indoorCycling])
    }

    func testFailingEndpointLeavesNoteButKeepsOthers() async throws {
        let transport = fullTransport()
        transport.routes.insert(("/usersummary-service/stats/hydration/daily/", 500, ""), at: 0)
        let source = source(transport)
        let days = try await source.dailyMetrics(from: day(2026, 12, 4), to: day(2026, 12, 4, hour: 20))
        XCTAssertEqual(days.first?.steps, 3000)
        XCTAssertNil(days.first?.hydrationMl)
        let notes = await source.notes()
        XCTAssertTrue(notes.contains { $0.hasPrefix("Trinkmenge:") }, "\(notes)")
    }

    func testLongRangeIsSplitIntoChunksOf28Days() async throws {
        let transport = fullTransport()
        let source = source(transport)
        // 3.10.–4.12.2026 = 63 Tage → 3 Abschnitte (28 + 28 + 7)
        let days = try await source.dailyMetrics(from: day(2026, 10, 3), to: day(2026, 12, 4, hour: 20))
        XCTAssertEqual(days.count, 63)
        XCTAssertEqual(days.first?.date, day(2026, 10, 3))
        XCTAssertEqual(days.last?.steps, 3000)
        let stepPaths = transport.requests.compactMap(\.url?.path).filter { $0.hasPrefix("/usersummary-service/stats/steps/daily/") }
        XCTAssertEqual(Set(stepPaths), [
            "/usersummary-service/stats/steps/daily/2026-11-07/2026-12-04",
            "/usersummary-service/stats/steps/daily/2026-10-10/2026-11-06",
            "/usersummary-service/stats/steps/daily/2026-10-03/2026-10-09"
        ])
        // Einzelabrufe für Lücken nur im jüngsten Abschnitt (8 Tage).
        let singleSleep = transport.requests.compactMap(\.url?.path).filter { $0.hasPrefix("/sleep-service/sleep/dailySleep") && !$0.contains("ByDate") }
        XCTAssertLessThanOrEqual(singleSleep.count, 8)
    }

    func testRejectedKeyFailsWholeRefresh() async {
        let transport = fullTransport()
        transport.tokenStatus = 401
        do {
            _ = try await source(transport).dailyMetrics(from: day(2026, 12, 4), to: day(2026, 12, 4))
            XCTFail("Fehler erwartet")
        } catch {
            XCTAssertEqual(error as? GarminError, .apiKeyRejected)
        }
    }
}

final class KeyReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    func increment() { lock.lock(); value += 1; lock.unlock() }
}
