import XCTest
@testable import HealthCore

final class NutritionTests: XCTestCase {
    private let today = day(2026, 12, 4, hour: 9)
    private let profile = NutritionProfile(sex: .male, birthYear: 1985, heightCm: 185, activity: .sittingWithSport)

    private var goalsWithoutDate: GoalSettings {
        GoalSettings(weight: WeightGoal(startKg: 95, startDate: day(2026, 12, 1), goalKg: 85))
    }

    // MARK: Grundtypen

    func testNutrientsScaleAndSum() {
        let oats = Nutrients(kcal: 370, proteinG: 13.5, carbsG: 58.7, fatG: 7, fiberG: 10)
        let portion = oats.scaled(toGrams: 50)
        XCTAssertEqual(portion.kcal, 185, accuracy: 0.001)
        XCTAssertEqual(portion.proteinG, 6.75, accuracy: 0.001)
        let sum = portion + Nutrients(kcal: 100, proteinG: 10)
        XCTAssertEqual(sum.kcal, 285, accuracy: 0.001)
        XCTAssertNil(sum.carbsG, "Unbekannt bleibt unbekannt")
    }

    func testLogItemCopiesNutrients() {
        let skyr = FoodItem(name: "Skyr", brand: "Marke", source: .openFoodFacts(barcode: "123"), per100g: Nutrients(kcal: 63, proteinG: 11))
        let items = [FoodLogItem(food: skyr, grams: 150, day: day(2026, 12, 4), meal: .breakfast),
                     FoodLogItem(food: skyr, grams: 50, day: day(2026, 12, 4), meal: .snack)]
        XCTAssertEqual(items[0].name, "Skyr (Marke)")
        XCTAssertEqual(items.totalNutrients.kcal, 126, accuracy: 0.001)
        XCTAssertEqual(items.totalNutrients.proteinG, 22, accuracy: 0.001)
    }

    func testMealSuggestionByTime() {
        XCTAssertEqual(Meal.suggested(at: day(2026, 12, 4, hour: 7), calendar: berlin), .breakfast)
        XCTAssertEqual(Meal.suggested(at: day(2026, 12, 4, hour: 12), calendar: berlin), .lunch)
        XCTAssertEqual(Meal.suggested(at: day(2026, 12, 4, hour: 19), calendar: berlin), .dinner)
        XCTAssertEqual(Meal.suggested(at: day(2026, 12, 4, hour: 16), calendar: berlin), .snack)
    }

    func testOldGoalsWithoutNutritionStillDecode() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(goalsWithoutDate)) as! [String: Any]
        json.removeValue(forKey: "nutrition")
        let decoded = try JSONDecoder().decode(GoalSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.nutrition)
    }

    // MARK: Tagesziel

    func testMifflinStJeor() {
        XCTAssertEqual(EnergyBalance.mifflinStJeor(weightKg: 95, heightCm: 185, age: 41, sex: .male), 1906.25, accuracy: 0.001)
        XCTAssertEqual(EnergyBalance.mifflinStJeor(weightKg: 70, heightCm: 168, age: 40, sex: .female), 1389, accuracy: 0.001)
    }

    func testFormulaTargetWithHalfPercentPerWeek() {
        let target = EnergyBalance.target(goals: goalsWithoutDate, profile: profile, currentWeightKg: 95, today: today, calendar: berlin)
        XCTAssertEqual(target.method, .formula)
        XCTAssertEqual(target.bmrKcal, 1906.25, accuracy: 0.01)
        XCTAssertEqual(target.maintenanceKcal, 3431.25, accuracy: 0.01)
        XCTAssertEqual(target.weeklyLossPercent, 0.5, accuracy: 0.0001)
        XCTAssertEqual(target.deficitKcal, 522.5, accuracy: 0.01)
        XCTAssertEqual(target.kcal, 2908.75, accuracy: 0.01)
        XCTAssertEqual(target.proteinG, 152, accuracy: 0.01)
    }

    func testPaceFromTargetDateIsClampedToOnePercent() {
        var goals = goalsWithoutDate
        goals.weight.targetDate = day(2027, 1, 15) // 10 kg in 6 Wochen → viel zu schnell
        let target = EnergyBalance.target(goals: goals, profile: profile, currentWeightKg: 95, today: today, calendar: berlin)
        XCTAssertEqual(target.weeklyLossPercent, 1.0, accuracy: 0.0001)
    }

    func testTargetNeverBelowBMR() {
        let tiny = NutritionProfile(sex: .male, birthYear: 1985, heightCm: 185, activity: .sedentary)
        var goals = goalsWithoutDate
        goals.weight.targetDate = day(2027, 1, 1)
        let target = EnergyBalance.target(goals: goals, profile: tiny, currentWeightKg: 95, today: today, calendar: berlin)
        XCTAssertGreaterThanOrEqual(target.kcal, target.bmrKcal)
    }

    func testNoDeficitWhenGoalReached() {
        let target = EnergyBalance.target(goals: goalsWithoutDate, profile: profile, currentWeightKg: 84.5, today: today, calendar: berlin)
        XCTAssertEqual(target.deficitKcal, 0)
        XCTAssertEqual(target.kcal, target.maintenanceKcal, accuracy: 0.01)
    }

    func testAdaptiveMaintenanceFromIntakeAndWeightTrend() {
        let start = berlin.startOfDay(for: today)
        var intake: [Date: Double] = [:]
        var weights: [DatedValue] = []
        for offset in 1...28 {
            let d = shifted(start, days: -offset)
            intake[d] = 2_500
            weights.append(DatedValue(date: d, value: 95 + 0.05 * Double(offset))) // −0,05 kg pro Tag
        }
        let target = EnergyBalance.target(goals: goalsWithoutDate, profile: profile, currentWeightKg: 95,
                                          intakeByDay: intake, weights: weights, today: today, calendar: berlin)
        XCTAssertEqual(target.method, .adaptive(days: 28))
        XCTAssertEqual(target.maintenanceKcal, 2_885, accuracy: 0.5) // 2.500 + 0,05 × 7.700
        XCTAssertEqual(target.kcal, 2_885 - 522.5, accuracy: 0.5)
    }

    func testAdaptiveIgnoresIncompleteDaysAndNeedsEnoughData() {
        let start = berlin.startOfDay(for: today)
        var intake: [Date: Double] = [:]
        var weights: [DatedValue] = []
        for offset in 1...20 {
            let d = shifted(start, days: -offset)
            intake[d] = offset <= 10 ? 2_500 : 600 // 10 Tage nur halb erfasst
            weights.append(DatedValue(date: d, value: 95))
        }
        let target = EnergyBalance.target(goals: goalsWithoutDate, profile: profile, currentWeightKg: 95,
                                          intakeByDay: intake, weights: weights, today: today, calendar: berlin)
        XCTAssertEqual(target.method, .formula)
    }

    func testAdaptiveIsBoundedByFormula() {
        let start = berlin.startOfDay(for: today)
        var intake: [Date: Double] = [:]
        var weights: [DatedValue] = []
        for offset in 1...28 {
            let d = shifted(start, days: -offset)
            intake[d] = 1_800
            weights.append(DatedValue(date: d, value: 95))
        }
        let target = EnergyBalance.target(goals: goalsWithoutDate, profile: profile, currentWeightKg: 95,
                                          intakeByDay: intake, weights: weights, today: today, calendar: berlin)
        XCTAssertEqual(target.maintenanceKcal, 3431.25 * 0.7, accuracy: 0.01)
    }

    func testWeightSlope() {
        let samples = (0..<10).map { DatedValue(date: shifted(day(2026, 11, 1), days: $0), value: 90 - 0.1 * Double($0)) }
        XCTAssertEqual(EnergyBalance.weightSlopePerDay(samples, calendar: berlin)!, -0.1, accuracy: 1e-9)
    }

    // MARK: Auswertung

    private func target(kcal: Double = 2_000, protein: Double = 150) -> NutritionTarget {
        NutritionTarget(kcal: kcal, proteinG: protein, maintenanceKcal: 2_500, bmrKcal: 1_800, deficitKcal: 500,
                        weeklyLossPercent: 0.5, method: .formula, explanation: ["Testziel"])
    }

    private func item(_ kcal: Double, _ protein: Double, on date: Date = day(2026, 12, 3)) -> FoodLogItem {
        FoodLogItem(day: date, meal: .lunch, name: "Test", grams: 100, per100g: Nutrients(kcal: kcal, proteinG: protein), source: .manual)
    }

    func testTenPercentToleranceForKcal() {
        XCTAssertEqual(NutritionEvaluation.kcalStatus(ratio: 0.9), .good)
        XCTAssertEqual(NutritionEvaluation.kcalStatus(ratio: 1.1), .good)
        XCTAssertEqual(NutritionEvaluation.kcalStatus(ratio: 1.15), .caution)
        XCTAssertEqual(NutritionEvaluation.kcalStatus(ratio: 0.75), .alert)
    }

    func testProteinIsMinimumTarget() {
        XCTAssertEqual(NutritionEvaluation.proteinStatus(ratio: 1.4), .good)
        XCTAssertEqual(NutritionEvaluation.proteinStatus(ratio: 0.9), .good)
        XCTAssertEqual(NutritionEvaluation.proteinStatus(ratio: 0.8), .caution)
        XCTAssertEqual(NutritionEvaluation.proteinStatus(ratio: 0.5), .alert)
    }

    func testCompleteDayEvaluation() {
        let result = NutritionEvaluation.evaluate(items: [item(1_500, 100), item(450, 45)], target: target(), isComplete: true)
        XCTAssertEqual(result.kcalStatus, .good)
        XCTAssertEqual(result.proteinStatus, .good)
        XCTAssertEqual(result.overall, .good)
        let low = NutritionEvaluation.evaluate(items: [item(1_950, 90)], target: target(), isComplete: true)
        XCTAssertEqual(low.overall, .alert)
    }

    func testTodayOnlyWarnsWhenOverTarget() {
        let morning = NutritionEvaluation.evaluate(items: [item(500, 30)], target: target(), isComplete: false)
        XCTAssertEqual(morning.kcalStatus, .neutral)
        XCTAssertEqual(morning.remainingKcal, 1_500, accuracy: 0.01)
        let over = NutritionEvaluation.evaluate(items: [item(2_400, 160)], target: target(), isComplete: false)
        XCTAssertEqual(over.kcalStatus, .caution)
        XCTAssertEqual(over.proteinStatus, .good)
    }

    func testDashboardTileWithoutProfileAsksForBodyData() {
        let tile = NutritionDashboard.tile(goals: goalsWithoutDate, items: [], days: [], now: today, calendar: berlin)
        XCTAssertEqual(tile.id, .nutrition)
        XCTAssertEqual(tile.status, .neutral)
        XCTAssertTrue(tile.detail.contains("Körperdaten"))
    }

    func testDashboardTileCountsDaysInTarget() {
        var goals = goalsWithoutDate
        goals.nutrition = profile
        let start = berlin.startOfDay(for: today)
        let days = [DailyMetrics(date: start, weightKg: 95)]
        // Ziel bei 95 kg: 2.908,75 kcal, 152 g Eiweiß
        let items = [item(2_900, 155, on: shifted(start, days: -1)), item(2_000, 155, on: shifted(start, days: -2)), item(800, 50, on: start)]
        let tile = NutritionDashboard.tile(goals: goals, items: items, days: days, now: today, calendar: berlin)
        XCTAssertEqual(tile.value, "800 kcal · 50 g Eiweiß")
        XCTAssertTrue(tile.detail.contains("1 von 2"), tile.detail)
        XCTAssertNotNil(tile.explanation)
    }

    // MARK: BLS

    private let csv = """
    code;name;kcal;protein;carbs;fat;fiber
    C133000;Hafer Flocken;370;13.5;58.7;7.0;10.0
    D701600;Haferflockenplätzchen;448;8.67;51.8;21.87;4.75
    M111000;Kuhmilch, Vollmilch, 3,5 % Fett;64;3.3;4.7;3.6;0
    U521100;Hähnchen Brustfilet, roh;104;23.6;0;1.0;
    X000001;Ohne Werte;;;;;
    """

    func testBLSParsesCSV() {
        let db = BLSDatabase(csv: csv)
        XCTAssertEqual(db.foods.count, 4, "Zeile ohne kcal wird übersprungen")
        let chicken = db.food(blsCode: "U521100")
        XCTAssertEqual(chicken?.per100g.proteinG, 23.6)
        XCTAssertNil(chicken?.per100g.fiberG)
        XCTAssertEqual(chicken?.id, BLSDatabase(csv: csv).food(blsCode: "U521100")?.id, "Stabile ID")
    }

    func testBLSSearchIgnoresCaseAndUmlauts() {
        let db = BLSDatabase(csv: csv)
        XCTAssertEqual(db.search("haehnchen").first?.name, "Hähnchen Brustfilet, roh")
        XCTAssertEqual(db.search("HÄHNCHEN roh").count, 1)
        XCTAssertEqual(db.match(name: "Milch")?.name, "Kuhmilch, Vollmilch, 3,5 % Fett")
        XCTAssertTrue(db.search("   ").isEmpty)
        XCTAssertEqual(db.resolve(name: "irgendwas", blsCode: "C133000")?.name, "Hafer Flocken")
        XCTAssertEqual(db.search("Haferflocken").map(\.name), ["Hafer Flocken", "Haferflockenplätzchen"], "Zusammengeschrieben findet getrennt, Grundlebensmittel zuerst")
    }

    // MARK: Open Food Facts

    func testOpenFoodFactsProductParsing() throws {
        let json = """
        {"code":"4001234567890","status":1,"product":{"product_name":"Skyr Natur","brands":"Milbona, Lidl",
        "serving_quantity":150,"serving_size":"150 g",
        "nutriments":{"energy-kcal_100g":63,"proteins_100g":11,"carbohydrates_100g":4,"fat_100g":0.2}}}
        """
        let food = try XCTUnwrap(OpenFoodFactsClient.parseProduct(Data(json.utf8)))
        XCTAssertEqual(food.displayName, "Skyr Natur (Milbona)")
        XCTAssertEqual(food.source, .openFoodFacts(barcode: "4001234567890"))
        XCTAssertEqual(food.per100g.kcal, 63)
        XCTAssertEqual(food.defaultPortion?.grams, 150)
    }

    func testOpenFoodFactsKilojouleFallbackAndMissingProduct() throws {
        let kj = """
        {"products":[{"code":"1","product_name_de":"Riegel","nutriments":{"energy_100g":"1673,6","proteins_100g":20}},
        {"code":"2","product_name":"Ohne Eiweiß","nutriments":{"energy-kcal_100g":100}}]}
        """
        let foods = try OpenFoodFactsClient.parseSearch(Data(kj.utf8))
        XCTAssertEqual(foods.count, 1)
        XCTAssertEqual(foods[0].per100g.kcal, 400, accuracy: 0.01)
        XCTAssertNil(try OpenFoodFactsClient.parseProduct(Data(#"{"status":0,"status_verbose":"product not found"}"#.utf8)))
    }
}

final class NutritionHistoryTests: XCTestCase {
    func testAveragePerLoggedDayForBreakfastAndSnacks() {
        let today = day(2026, 12, 4)
        func entry(_ offset: Int, _ meal: Meal, _ kcal: Double) -> FoodLogItem {
            FoodLogItem(day: shifted(today, days: offset), meal: meal, name: "x", grams: 100, per100g: Nutrients(kcal: kcal, proteinG: 10), source: .manual)
        }
        let items = [entry(-1, .breakfast, 400), entry(-1, .dinner, 900), entry(-2, .snack, 200), entry(-3, .lunch, 700),
                     entry(0, .breakfast, 999), entry(-20, .breakfast, 999)]
        let result = items.averagePerLoggedDay(meals: [.breakfast, .snack], before: today, calendar: berlin)
        XCTAssertEqual(result.loggedDays, 3)
        XCTAssertEqual(result.average.kcal, 200, accuracy: 0.001) // (400 + 200) / 3
    }
}
