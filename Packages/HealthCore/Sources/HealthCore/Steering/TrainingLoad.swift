import Foundation

/// Fitness, Ermüdung und Form aus der Tageslast (Session-RPE × min, Foster et al. 2001).
///
/// Banister-Impuls-Antwort-Modell (Banister 1975) in der Form des TrainingPeaks Performance Management Chart:
/// - Fitness (CTL) = gleitendes, exponentiell gewichtetes Mittel über 42 Tage
/// - Ermüdung (ATL) = dasselbe über 7 Tage
/// - Form (TSB) = Fitness − Ermüdung, jeweils mit dem Stand vom Vorabend (also „vor dem heutigen Training“)
///
/// Die Werte sind Tagesmittel in AU (sRPE × min pro Tag). Das Acute:Chronic-Verhältnis wird bewusst
/// nicht als Regel benutzt (Impellizzeri et al. 2020).
public struct TrainingLoadDay: Sendable, Equatable {
    public var date: Date
    /// Last dieses Tages (sRPE × min).
    public var load: Int
    /// Fitness am Ende des Tages.
    public var fitness: Double
    /// Ermüdung am Ende des Tages.
    public var fatigue: Double
}

public struct TrainingLoadStatus: Sendable, Equatable {
    /// Fitness mit Stand Vorabend.
    public var fitness: Double
    /// Ermüdung mit Stand Vorabend.
    public var fatigue: Double
    /// Erster Tag mit erfasster Session-RPE.
    public var firstRatedDay: Date
    /// Tage seit der ersten erfassten Einheit (einschließlich heute).
    public var daysOfData: Int
    /// Last heute (bisher erfasste Einheiten).
    public var todayLoad: Int
    /// Summe der Last der letzten 7 Tage (einschließlich heute).
    public var last7DaysLoad: Int

    /// Form = Fitness − Ermüdung.
    public var form: Double { fitness - fatigue }

    /// Anlaufphase: Fitness braucht Wochen, bis sie aussagekräftig ist.
    public var isWarmingUp: Bool { daysOfData < TrainingLoad.minimumDays }

    /// Ermüdung mehr als 30 % über der Fitness (Praxiswert, TrainingPeaks; Konzept Steuerung).
    public var isFatigueHigh: Bool {
        !isWarmingUp && fitness > 0 && fatigue > fitness * (1 + TrainingLoad.fatigueExcess)
    }
}

public enum TrainingLoad {
    public static let fitnessDays = 42.0
    public static let fatigueDays = 7.0
    /// Ab so vielen Tagen seit der ersten erfassten Einheit gilt die Form als belastbar.
    public static let minimumDays = 28
    /// Ermüdung > Fitness × 1,3 → gelbes Signal.
    public static let fatigueExcess = 0.3

    /// Verlauf vom ersten bewerteten Tag bis `today`. Tage ohne Einheit zählen mit Last 0.
    public static func series(_ ratings: [SessionRating], through today: Date, calendar: Calendar) -> [TrainingLoadDay] {
        let end = calendar.startOfDay(for: today)
        let perDay = JournalEvaluation.dailyLoad(ratings, calendar: calendar)
        guard let first = perDay.keys.min(), first <= end else { return [] }
        var result: [TrainingLoadDay] = []
        var fitness = 0.0, fatigue = 0.0
        var current = first
        while current <= end {
            let load = perDay[current] ?? 0
            fitness += (Double(load) - fitness) / fitnessDays
            fatigue += (Double(load) - fatigue) / fatigueDays
            result.append(TrainingLoadDay(date: current, load: load, fitness: fitness, fatigue: fatigue))
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return result
    }

    /// Stand am Morgen von `today`. `nil`, solange noch keine Einheit bewertet wurde.
    public static func status(_ ratings: [SessionRating], on today: Date, calendar: Calendar) -> TrainingLoadStatus? {
        let end = calendar.startOfDay(for: today)
        let series = series(ratings, through: end, calendar: calendar)
        guard let first = series.first else { return nil }
        let yesterday = series.last { $0.date < end }
        let todayLoad = series.last.flatMap { $0.date == end ? $0.load : nil } ?? 0
        let weekStart = calendar.date(byAdding: .day, value: -6, to: end) ?? end
        let last7 = series.filter { $0.date >= weekStart }.reduce(0) { $0 + $1.load }
        let days = (calendar.dateComponents([.day], from: first.date, to: end).day ?? 0) + 1
        return TrainingLoadStatus(
            fitness: yesterday?.fitness ?? 0,
            fatigue: yesterday?.fatigue ?? 0,
            firstRatedDay: first.date,
            daysOfData: days,
            todayLoad: todayLoad,
            last7DaysLoad: last7
        )
    }
}
