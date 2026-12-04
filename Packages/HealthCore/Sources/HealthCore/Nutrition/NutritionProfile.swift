import Foundation

/// Körperdaten für den Grundumsatz. Liegen in den Zielen (`GoalSettings.nutrition`), damit sie mit
/// der Zielabfrage zusammen gepflegt werden.
public struct NutritionProfile: Sendable, Equatable, Codable {
    public enum Sex: String, Sendable, CaseIterable, Codable {
        case male, female

        public var displayName: String { self == .male ? "Männlich" : "Weiblich" }
    }

    /// Körperliche Aktivität im Alltag ohne gezielten Sport plus Sport (PAL-Stufen nach DGE).
    public enum ActivityLevel: String, Sendable, CaseIterable, Codable {
        case sedentary, mostlySitting, sittingWithSport, standing

        /// Physical Activity Level (Gesamtumsatz / Grundumsatz).
        public var pal: Double {
            switch self {
            case .sedentary: return 1.4
            case .mostlySitting: return 1.6
            case .sittingWithSport: return 1.8
            case .standing: return 2.0
            }
        }

        public var displayName: String {
            switch self {
            case .sedentary: return "Sitzend, kaum Bewegung (PAL 1,4)"
            case .mostlySitting: return "Überwiegend sitzend, etwas Gehen (PAL 1,6)"
            case .sittingWithSport: return "Sitzend + 4–5× Sport pro Woche (PAL 1,8)"
            case .standing: return "Stehend/gehend + Sport (PAL 2,0)"
            }
        }

        public static let source = "PAL-Stufen: DGE, D-A-CH-Referenzwerte Energie (2015); +0,3 für 4–5× 30–60 min Sport pro Woche"
    }

    public var sex: Sex
    public var birthYear: Int
    public var heightCm: Double
    public var activity: ActivityLevel
    /// Eiweiß in g je kg Körpergewicht (Standard 1,6, Morton et al. 2018).
    public var proteinPerKg: Double

    public init(sex: Sex = .male, birthYear: Int = 1985, heightCm: Double = 185, activity: ActivityLevel = .sittingWithSport, proteinPerKg: Double = 1.6) {
        self.sex = sex
        self.birthYear = birthYear
        self.heightCm = heightCm
        self.activity = activity
        self.proteinPerKg = proteinPerKg
    }

    public func age(on date: Date, calendar: Calendar = .germanWeek) -> Int {
        calendar.component(.year, from: date) - birthYear
    }

    public static let proteinSource = "Morton et al. 2018, Br J Sports Med 52:376–384 (Nutzen bis ca. 1,6 g/kg/Tag)"

    /// Eingabefehler, die das Speichern verhindern.
    public func problems(on date: Date, calendar: Calendar = .germanWeek) -> [String] {
        var problems: [String] = []
        if !(14...100).contains(age(on: date, calendar: calendar)) { problems.append("Geburtsjahr bitte prüfen.") }
        if !(120...230).contains(heightCm) { problems.append("Größe bitte zwischen 120 und 230 cm angeben.") }
        if !(0.8...2.5).contains(proteinPerKg) { problems.append("Eiweiß bitte zwischen 0,8 und 2,5 g/kg.") }
        return problems
    }
}
