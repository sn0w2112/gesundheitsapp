import Foundation

/// Abgleich eines Tages gegen das Tagesziel: kcal ±10 %, Eiweiß mindestens 90 % des Ziels.
/// Toleranz ±10 %: realistische Genauigkeit von Nährwertangaben und Abwiegen (EU erlaubt bei Energieangaben
/// ±20 %, Verordnung 1169/2011 Leitfaden), Selbstbeobachtung wirkt über Regelmäßigkeit (Burke et al. 2011).
public enum NutritionEvaluation {
    public static let tolerance = 0.10
    public static let source = "Burke et al. 2011, J Am Diet Assoc 111:92–102 (Self-Monitoring)"

    public struct DayResult: Sendable, Equatable {
        public var intake: Nutrients
        public var target: NutritionTarget
        /// Tag ist vorbei (gestern oder älter). Heute wird nur „bisher“ gezeigt.
        public var isComplete: Bool
        public var kcalStatus: TileStatus
        public var proteinStatus: TileStatus

        public var kcalRatio: Double { target.kcal > 0 ? intake.kcal / target.kcal : 0 }
        public var proteinRatio: Double { target.proteinG > 0 ? intake.proteinG / target.proteinG : 0 }
        public var remainingKcal: Double { target.kcal - intake.kcal }
        public var remainingProteinG: Double { target.proteinG - intake.proteinG }

        public var overall: TileStatus {
            let order: [TileStatus] = [.alert, .caution, .mild, .good, .neutral]
            return order.first { $0 == kcalStatus || $0 == proteinStatus } ?? .neutral
        }
    }

    public static func kcalStatus(ratio: Double) -> TileStatus {
        let deviation = abs(ratio - 1)
        if deviation <= tolerance + 1e-9 { return .good }
        if deviation <= 2 * tolerance + 1e-9 { return .caution }
        return .alert
    }

    public static func proteinStatus(ratio: Double) -> TileStatus {
        if ratio >= 1 - tolerance - 1e-9 { return .good }
        if ratio >= 1 - 2.5 * tolerance - 1e-9 { return .caution }
        return .alert
    }

    public static func evaluate(items: [FoodLogItem], target: NutritionTarget, isComplete: Bool) -> DayResult {
        let intake = items.totalNutrients
        var result = DayResult(intake: intake, target: target, isComplete: isComplete, kcalStatus: .neutral, proteinStatus: .neutral)
        if isComplete && !items.isEmpty {
            result.kcalStatus = kcalStatus(ratio: result.kcalRatio)
            result.proteinStatus = proteinStatus(ratio: result.proteinRatio)
        } else if !isComplete {
            // Heute: nur warnen, wenn das Ziel schon überschritten ist.
            if result.kcalRatio > 1 + tolerance { result.kcalStatus = .caution }
            if result.proteinRatio >= 1 - tolerance { result.proteinStatus = .good }
        }
        return result
    }

    /// Kachel fürs Dashboard: heute bisher, dazu die Trefferquote der letzten 7 Tage.
    public static func tile(today: DayResult, lastDays: [DayResult]) -> DashboardTile {
        let kcal = Int(today.intake.kcal.rounded())
        let goal = Int(today.target.kcal.rounded())
        let protein = Int(today.intake.proteinG.rounded())
        let proteinGoal = Int(today.target.proteinG.rounded())
        let logged = lastDays.filter { $0.intake.kcal > 0 }
        let hits = logged.filter { $0.kcalStatus == .good && $0.proteinStatus == .good }.count
        let weekText = logged.isEmpty ? "letzte 7 Tage: nichts erfasst" : "letzte 7 Tage: \(hits) von \(logged.count) erfassten Tagen im Ziel"
        let rest = today.remainingKcal
        let restText = rest >= 0 ? "noch \(GermanFormat.integer(Int(rest.rounded()))) kcal" : "\(GermanFormat.integer(Int((-rest).rounded()))) kcal drüber"

        var lines: [TileExplanation.Line] = [
            .init(title: "Energie heute", value: "\(GermanFormat.integer(kcal)) / \(GermanFormat.integer(goal)) kcal",
                  text: "Ziel ±10 % (\(GermanFormat.integer(Int((today.target.kcal * 0.9).rounded())))–\(GermanFormat.integer(Int((today.target.kcal * 1.1).rounded()))) kcal)",
                  status: today.kcalStatus, source: EnergyBalance.source),
            .init(title: "Eiweiß heute", value: "\(protein) / \(proteinGoal) g",
                  text: "Ziel: mindestens 90 % erreichen", status: today.proteinStatus, source: NutritionProfile.proteinSource)
        ]
        for line in today.target.explanation.enumerated() {
            lines.append(.init(title: "Rechnung \(line.offset + 1)", value: "", text: line.element, status: .neutral))
        }
        lines.append(.init(title: "Woche", value: logged.isEmpty ? "–" : "\(hits)/\(logged.count)", text: weekText,
                           status: logged.isEmpty ? .neutral : (Double(hits) / Double(logged.count) >= 0.7 ? .good : .caution),
                           source: source))

        return DashboardTile(
            id: .nutrition, title: "Ernährung", symbol: "fork.knife",
            value: "\(GermanFormat.integer(kcal)) kcal · \(protein) g Eiweiß",
            detail: "\(restText), Eiweiß \(protein)/\(proteinGoal) g · \(weekText)",
            progress: min(today.kcalRatio, 1),
            status: today.isComplete ? today.overall : (today.kcalStatus == .caution ? .caution : .neutral),
            explanation: TileExplanation(summary: "Tagesziel \(GermanFormat.integer(goal)) kcal und \(proteinGoal) g Eiweiß", lines: lines,
                                         notes: ["Kleine Abweichungen sind normal: Packungsangaben und Abwiegen sind selbst nur auf etwa ±10 % genau."])
        )
    }
}
