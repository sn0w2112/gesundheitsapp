import Foundation

/// Übersetzt Garmin-Antworten in die App-Modelle. Reine Funktionen, vollständig per Unit-Test geprüft.
///
/// Feldnamen entsprechen dem, was Garmin Connect für dieselben Pfade liefert; weil die Personal API ihre
/// Formate nicht veröffentlicht, sind je Wert mehrere Kandidaten hinterlegt (erster Treffer gewinnt).
public enum GarminMapping {
    public enum Field {
        public static let steps = ["totalSteps", "steps"]
        public static let hydrationMl = ["valueInML", "totalIntakeInML", "intakeInML", "value"]
        public static let stress = ["overallStressLevel", "averageStressLevel", "avgStressLevel", "averageStress"]
        public static let weight = ["weight"]
        public static let sleepSeconds = ["sleepTimeSeconds", "totalSleepSeconds", "sleepTimeInSeconds", "totalSleepTimeSeconds", "sleepDurationInSeconds"]
        public static let hrvLastNight = ["lastNightAvg", "lastNightAverage", "avgOvernightHrv"]
        public static let hrvStatus = ["status", "hrvStatus"]
        public static let restingHeartRate = ["restingHeartRate", "restingValue", "restingHR", "restingHeartRateValue"]
    }

    /// Tag → Zahl aus einer Antwort mit Tageswerten. Fehlende/negative Werte werden ignoriert.
    public static func dailyNumbers(_ json: Any, keys: [String], maxDepth: Int = 3) -> [String: Double] {
        var result: [String: Double] = [:]
        for (day, record) in GarminJSON.datedRecords(in: json) where result[day] == nil {
            if let value = GarminJSON.number(in: record, keys: keys, maxDepth: maxDepth), value >= 0 {
                result[day] = value
            }
        }
        return result
    }

    /// Gewicht in kg. Garmin speichert Gewicht in Gramm (z. B. 95000); Werte unter 500 gelten schon als kg.
    public static func weightKg(_ json: Any) -> [String: Double] {
        dailyNumbers(json, keys: Field.weight).compactMapValues { raw in
            guard raw > 0 else { return nil }
            let kg = raw >= 500 ? raw / 1000 : raw
            return (kg * 10).rounded() / 10
        }
    }

    /// Trinkmenge in ml. Kleine Werte (< 20) werden als Liter gedeutet.
    public static func hydrationMl(_ json: Any) -> [String: Int] {
        dailyNumbers(json, keys: Field.hydrationMl).mapValues { raw in
            Int((raw < 20 && raw > 0 ? raw * 1000 : raw).rounded())
        }
    }

    public static func hrvStatus(_ text: String?) -> HRVStatus? {
        switch text?.uppercased() {
        case "BALANCED": return .balanced
        case "UNBALANCED": return .unbalanced
        case "LOW": return .low
        case "POOR": return .poor
        default: return nil
        }
    }

    /// HRV letzte Nacht (ms) und Status je Tag.
    public static func hrv(_ json: Any) -> [String: (ms: Double?, status: HRVStatus?)] {
        var result: [String: (ms: Double?, status: HRVStatus?)] = [:]
        for (day, record) in GarminJSON.datedRecords(in: json) where result[day] == nil {
            let ms = GarminJSON.number(in: record, keys: Field.hrvLastNight).flatMap { $0 > 0 ? $0 : nil }
            let status = hrvStatus(GarminJSON.string(in: record, keys: Field.hrvStatus))
            if ms != nil || status != nil { result[day] = (ms, status) }
        }
        return result
    }

    // MARK: - Aktivitäten

    /// Garmin-Aktivitätstyp (`activityType.typeKey`) → Sportart der App.
    public static func activityType(typeKey: String?, eventTypeKey: String? = nil) -> ActivityType {
        let key = (typeKey ?? "").lowercased()
        let isCommute = ["transportation", "commute", "commuting"].contains((eventTypeKey ?? "").lowercased())
        switch key {
        case "indoor_cycling", "virtual_ride":
            return .indoorCycling
        case "gravel_cycling":
            return .gravelCycling
        case "road_biking", "cycling":
            return isCommute ? .commuteCycling : .roadCycling
        case "commuting", "bike_commuting", "e_bike_fitness":
            return .commuteCycling
        case "track_running":
            return .trackRunning
        case "running", "street_running", "treadmill_running", "trail_running", "indoor_running", "virtual_run":
            return .running
        case "strength_training":
            return .strength
        case "pilates", "core_training":
            return .core
        case "lap_swimming", "open_water_swimming", "swimming":
            return .swimming
        default:
            return .other
        }
    }

    public static func activities(_ json: Any, calendar: Calendar) -> [Activity] {
        GarminJSON.records(withKey: "activityId", in: json).compactMap { record in
            guard let idNumber = GarminJSON.double(record["activityId"]) else { return nil }
            let start: Date?
            if let local = record["startTimeLocal"] as? String {
                start = GarminJSON.localDateTime(local, calendar: calendar)
            } else if let millis = GarminJSON.double(record["beginTimestamp"]) {
                start = Date(timeIntervalSince1970: millis / 1000)
            } else if let gmt = record["startTimeGMT"] as? String {
                var utc = calendar
                utc.timeZone = TimeZone(identifier: "UTC")!
                start = GarminJSON.localDateTime(gmt, calendar: utc)
            } else {
                start = nil
            }
            guard let start else { return nil }
            let seconds = GarminJSON.double(record["duration"])
                ?? GarminJSON.double(record["elapsedDuration"])
                ?? GarminJSON.double(record["movingDuration"]) ?? 0
            let typeKey = (record["activityType"] as? [String: Any])?["typeKey"] as? String
                ?? (record["activityTypeDTO"] as? [String: Any])?["typeKey"] as? String
            let eventKey = (record["eventType"] as? [String: Any])?["typeKey"] as? String
                ?? (record["eventTypeDTO"] as? [String: Any])?["typeKey"] as? String
            return Activity(
                id: String(Int64(idNumber)),
                start: start,
                type: activityType(typeKey: typeKey, eventTypeKey: eventKey),
                durationMinutes: Int((seconds / 60).rounded())
            )
        }
    }
}
