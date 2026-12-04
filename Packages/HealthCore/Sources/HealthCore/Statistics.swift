import Foundation

public struct DatedValue: Sendable, Equatable {
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public enum Statistics {
    public static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// Mittelwert über ein Fenster von `days` Kalendertagen, das am Tag `day` endet.
    /// Mehrere Messungen am selben Tag werden zuerst zu einem Tageswert gemittelt.
    /// Liegen weniger als `minimumDays` Tage mit Messung im Fenster, ist das Ergebnis `nil`.
    public static func windowMean(
        _ samples: [DatedValue],
        days: Int = 7,
        endingOn day: Date,
        calendar: Calendar,
        minimumDays: Int = 1
    ) -> Double? {
        let end = calendar.startOfDay(for: day)
        guard days > 0, let start = calendar.date(byAdding: .day, value: -(days - 1), to: end) else { return nil }

        var perDay: [Date: [Double]] = [:]
        for sample in samples {
            let sampleDay = calendar.startOfDay(for: sample.date)
            guard sampleDay >= start && sampleDay <= end else { continue }
            perDay[sampleDay, default: []].append(sample.value)
        }
        guard perDay.count >= max(minimumDays, 1) else { return nil }
        return mean(perDay.values.compactMap { mean($0) })
    }
}
