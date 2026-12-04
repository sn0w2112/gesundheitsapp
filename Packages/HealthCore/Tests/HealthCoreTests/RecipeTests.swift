import XCTest
@testable import HealthCore

final class RecipeTests: XCTestCase {
    private let now = day(2026, 12, 4, hour: 20)

    private let sampleJSON = """
    Hier ist deine Datei:
    ```json
    {
      "format": "gesundheitsapp-import",
      "version": 1,
      "recipes": [
        {
          "key": "linsen-dal",
          "title": "Rote-Linsen-Dal",
          "servings": 4,
          "portionWeightG": 400,
          "meals": ["lunch", "dinner"],
          "ingredients": [
            { "name": "Rote Linsen", "grams": 250, "category": "dry" },
            { "name": "Zwiebel", "amount": 2, "unit": "Stück", "grams": 160, "category": "produce" },
            { "name": "Tomaten", "amount": 0.4, "unit": "kg", "category": "canned" },
            { "name": "Olivenöl", "amount": 1, "unit": "EL", "grams": 10, "category": "spices", "pantry": true },
            { "name": "Koriander", "grams": 10, "category": "produce", "optional": true }
          ],
          "perServing": { "kcal": 380, "proteinG": 19 }
        },
        {
          "title": "Hähnchen-Bowl",
          "servings": 1,
          "meals": ["lunch"],
          "ingredients": [
            { "name": "Hähnchenbrust", "grams": 150, "category": "meatFish" },
            { "name": "Zwiebel", "amount": 1, "unit": "Stück", "grams": 80, "category": "produce" }
          ],
          "perServing": { "kcal": 520, "proteinG": 45 }
        }
      ],
      "weekPlan": {
        "startDate": "2026-12-07",
        "meals": [
          { "date": "2026-12-07", "slot": "lunch", "recipe": "haehnchen-bowl" },
          { "date": "2026-12-07", "slot": "dinner", "recipe": "linsen-dal", "myPortionG": 500 },
          { "date": "2026-12-08", "slot": "dinner", "recipe": "Linsen Dal", "portions": 2 }
        ]
      }
    }
    ```
    Guten Appetit!
    """

    func testParsesRecipesAndPlanFromChatText() throws {
        let preview = try RecipeImport.parse(sampleJSON, existing: [], now: now, calendar: berlin)
        XCTAssertEqual(preview.newRecipes.count, 2)
        XCTAssertTrue(preview.updatedRecipes.isEmpty)
        XCTAssertTrue(preview.warnings.isEmpty, "\(preview.warnings)")

        let dal = try XCTUnwrap(preview.newRecipes.first { $0.key == "linsen-dal" })
        XCTAssertEqual(dal.ingredients.count, 5)
        XCTAssertEqual(dal.ingredients[2].grams, 400, "kg wird in Gramm umgerechnet")
        XCTAssertEqual(dal.ingredients[1].category, .produce)
        XCTAssertTrue(dal.ingredients[3].isPantry)
        XCTAssertEqual(dal.totalIngredientGrams, 820, "optionale Zutaten zählen nicht")
        XCTAssertEqual(dal.estimatedPerServing?.kcal, 380)

        let bowl = try XCTUnwrap(preview.newRecipes.first { $0.key == "haehnchen-bowl" })
        XCTAssertEqual(bowl.meals, [.lunch])
        XCTAssertEqual(bowl.effectivePortionWeightG, 230, "ohne Angabe: Rohgewicht ÷ Portionen")

        let plan = try XCTUnwrap(preview.weekPlan)
        XCTAssertEqual(plan.startDate, day(2026, 12, 7))
        XCTAssertEqual(plan.meals.count, 3)
        XCTAssertEqual(plan.meals[0].slot, .lunch)
        XCTAssertEqual(plan.meals[0].recipeID, bowl.id)
        XCTAssertEqual(plan.meals[1].myPortionG, 500)
        XCTAssertEqual(plan.meals[2].recipeID, dal.id, "Kurzname wird normalisiert")
        XCTAssertEqual(plan.meals[2].portions, 2)
    }

    func testExistingRecipeKeepsIDAndPlanMayReferenceIt() throws {
        let old = Recipe(key: "linsen-dal", title: "Alt", servings: 2, ingredients: [RecipeIngredient(name: "Linsen", grams: 100)])
        let text = """
        {"format":"gesundheitsapp-import","version":1,
         "recipes":[{"key":"linsen-dal","title":"Neu","servings":4,"ingredients":[{"name":"Linsen","grams":250}]}]}
        """
        let preview = try RecipeImport.parse(text, existing: [old], now: now, calendar: berlin)
        XCTAssertTrue(preview.newRecipes.isEmpty)
        XCTAssertEqual(preview.updatedRecipes.first?.id, old.id)
        XCTAssertEqual(preview.updatedRecipes.first?.title, "Neu")

        let planOnly = """
        {"format":"gesundheitsapp-import","version":1,
         "weekPlan":{"startDate":"2026-12-07","meals":[{"date":"2026-12-09","slot":"dinner","recipe":"linsen-dal"}]}}
        """
        let planPreview = try RecipeImport.parse(planOnly, existing: [old], now: now, calendar: berlin)
        XCTAssertEqual(planPreview.weekPlan?.meals.first?.recipeID, old.id)
    }

    func testReportsAllErrorsInGerman() {
        let text = """
        {"format":"gesundheitsapp-import","version":1,
         "recipes":[{"key":"a","title":"A","servings":0,"ingredients":[{"name":"Ei","amount":2,"unit":"Stück"}]}],
         "weekPlan":{"startDate":"2026-12-07","meals":[{"date":"2026-12-07","slot":"breakfast","recipe":"a"},
                                                      {"date":"2026-12-07","slot":"lunch","recipe":"gibt-es-nicht"}]}}
        """
        XCTAssertThrowsError(try RecipeImport.parse(text, existing: [], now: now, calendar: berlin)) { error in
            let messages = (error as? RecipeImport.Failure)?.messages ?? []
            XCTAssertTrue(messages.contains { $0.contains("servings") }, "\(messages)")
            XCTAssertTrue(messages.contains { $0.contains("„Ei“ braucht „grams“") }, "\(messages)")
            XCTAssertTrue(messages.contains { $0.contains("lunch oder dinner") }, "\(messages)")
            XCTAssertTrue(messages.contains { $0.contains("gibt-es-nicht") }, "\(messages)")
        }
    }

    func testRejectsWrongFormatAndMissingJSON() {
        XCTAssertThrowsError(try RecipeImport.parse("Kein JSON hier", existing: []))
        XCTAssertThrowsError(try RecipeImport.parse(#"{"format":"anderes","version":1,"recipes":[]}"#, existing: []))
        XCTAssertThrowsError(try RecipeImport.parse(#"{"format":"gesundheitsapp-import"}"#, existing: [])) { error in
            XCTAssertTrue("\(error)".contains("version"), "\(error)")
        }
    }

    func testWarnsAboutUnknownCategoryAndDateOutsideWeek() throws {
        let text = """
        {"format":"gesundheitsapp-import","version":1,
         "recipes":[{"key":"a","title":"A","servings":1,"ingredients":[{"name":"X","grams":10,"category":"Gemüse"}]}],
         "weekPlan":{"startDate":"2026-12-07","meals":[{"date":"2026-12-20","slot":"lunch","recipe":"a"}]}}
        """
        let preview = try RecipeImport.parse(text, existing: [], now: now, calendar: berlin)
        XCTAssertEqual(preview.newRecipes.first?.ingredients.first?.category, .other)
        XCTAssertEqual(preview.warnings.count, 2, "\(preview.warnings)")
    }

    func testSlug() {
        XCTAssertEqual(RecipeImport.slug("Hähnchen-Bowl mit Süßkartoffel!"), "haehnchen-bowl-mit-suesskartoffel")
        XCTAssertEqual(RecipeImport.slug("  Linsen  Dal "), "linsen-dal")
    }

    // MARK: Einkaufsliste

    func testShoppingListScalesMergesAndSorts() throws {
        let preview = try RecipeImport.parse(sampleJSON, existing: [], now: now, calendar: berlin)
        let plan = try XCTUnwrap(preview.weekPlan)
        let profile = KitchenProfile(adults: 2, children: 2) // Haushalt = 3 Portionen, mittags nur ich
        let list = ShoppingList.build(plan: plan, recipes: preview.allRecipes, profile: profile)

        // Dal: Montag 3 Portionen (Faktor 0,75) + Dienstag 2 Portionen (0,5) = 1,25 × Rezept
        let dry = try XCTUnwrap(list.sections.first { $0.category == .dry })
        XCTAssertEqual(dry.items.first?.grams ?? 0, 312.5, accuracy: 0.01)

        // Zwiebeln: Dal 2 × 1,25 = 2,5 Stück + Bowl 1 Stück = 3,5 Stück, 280 g
        let produce = try XCTUnwrap(list.sections.first { $0.category == .produce })
        let onion = try XCTUnwrap(produce.items.first { $0.name == "Zwiebel" })
        XCTAssertEqual(onion.count ?? 0, 3.5, accuracy: 0.01)
        XCTAssertEqual(onion.grams, 280, accuracy: 0.01)
        XCTAssertEqual(onion.amountText, "3,5 Stück (≈ 280 g)")
        XCTAssertEqual(onion.recipes.count, 2)
        XCTAssertFalse(produce.items.contains { $0.name == "Koriander" }, "optionale Zutaten nicht einkaufen")

        XCTAssertEqual(list.pantry.map(\.name), ["Olivenöl"])
        XCTAssertEqual(list.sections.map(\.category), [.produce, .meatFish, .dry, .canned])
        XCTAssertTrue(list.plainText().contains("Vorrat prüfen\n- Olivenöl"))
    }

    func testFormatGrams() {
        XCTAssertEqual(ShoppingList.formatGrams(312.5), "320 g")
        XCTAssertEqual(ShoppingList.formatGrams(12), "15 g")
        XCTAssertEqual(ShoppingList.formatGrams(1260), "1,3 kg")
    }

    // MARK: Nährwerte und Tagesbilanz

    private func foods() -> [String: FoodItem] {
        [
            "Rote Linsen": FoodItem(name: "Linsen rot", source: .bls(code: "H"), per100g: Nutrients(kcal: 340, proteinG: 24)),
            "Zwiebel": FoodItem(name: "Zwiebel", source: .bls(code: "G"), per100g: Nutrients(kcal: 30, proteinG: 1)),
            "Tomaten": FoodItem(name: "Tomaten", source: .bls(code: "T"), per100g: Nutrients(kcal: 20, proteinG: 1)),
            "Olivenöl": FoodItem(name: "Olivenöl", source: .bls(code: "O"), per100g: Nutrients(kcal: 900, proteinG: 0)),
        ]
    }

    func testNutritionFromDatabaseFallsBackToEstimate() throws {
        let preview = try RecipeImport.parse(sampleJSON, existing: [], now: now, calendar: berlin)
        let dal = try XCTUnwrap(preview.newRecipes.first { $0.key == "linsen-dal" })
        let table = foods()

        let full = try XCTUnwrap(RecipeNutrition.calculate(dal) { table[$0.name] })
        XCTAssertEqual(full.basis, .database)
        // 250×3,4 + 160×0,3 + 400×0,2 + 10×9 = 850 + 48 + 80 + 90 = 1068 kcal ÷ 4
        XCTAssertEqual(full.perServing.kcal, 267, accuracy: 0.01)
        XCTAssertEqual(full.forPortion(grams: 800).kcal, 534, accuracy: 0.01, "800 g = 2 Portionen à 400 g")

        let none = try XCTUnwrap(RecipeNutrition.calculate(dal) { _ in nil })
        XCTAssertEqual(none.basis, .estimate)
        XCTAssertEqual(none.perServing.kcal, 380)
        XCTAssertEqual(none.unmatched.count, 4)

        let partial = try XCTUnwrap(RecipeNutrition.calculate(dal) { $0.name == "Rote Linsen" ? table[$0.name] : nil })
        XCTAssertEqual(partial.basis, .mixed)
        // 850/4 + 380 × (1 − 250/820)
        XCTAssertEqual(partial.perServing.kcal, 212.5 + 380 * (570.0 / 820.0), accuracy: 0.01)

        var noEstimate = dal
        noEstimate.estimatedPerServing = nil
        XCTAssertNil(RecipeNutrition.calculate(noEstimate) { _ in nil })
    }

    func testPlanDayCheckAgainstTarget() throws {
        let preview = try RecipeImport.parse(sampleJSON, existing: [], now: now, calendar: berlin)
        let plan = try XCTUnwrap(preview.weekPlan)
        let target = Nutrients(kcal: 2_000, proteinG: 150)
        let other = Nutrients(kcal: 600, proteinG: 35)
        let checks = PlanDayCheck.check(plan: plan, recipes: preview.allRecipes, target: target, otherMeals: other,
                                        lookup: { _ in nil }, calendar: berlin)
        XCTAssertEqual(checks.count, 7)
        // Montag: Bowl 520 kcal/45 g + Dal 500 g (380/400 × 500 = 475 kcal, 23,75 g) + 600/35
        let monday = checks[0]
        XCTAssertEqual(monday.total.kcal, 1_595, accuracy: 0.01)
        XCTAssertEqual(monday.kcalDeviation, -0.2025, accuracy: 0.0001)
        XCTAssertFalse(monday.kcalWithinTolerance)
        XCTAssertFalse(monday.proteinReached)
        XCTAssertEqual(monday.missingMeals, 0)
        XCTAssertTrue(monday.summary.hasPrefix("1.595 von 2.000 kcal (−20 %)"), monday.summary)

        let wednesday = checks[2]
        XCTAssertEqual(wednesday.planned, .zero)
    }

    // MARK: Profil und Texte für Claude

    func testProfilePortionsAndOtherMeals() {
        let profile = KitchenProfile(adults: 2, children: 1, childPortionFactor: 0.5)
        XCTAssertEqual(profile.householdPortions, 2.5)
        XCTAssertEqual(profile.defaultPortions(for: .lunch), 1)
        XCTAssertEqual(profile.defaultPortions(for: .dinner), 2.5)
        let average = Nutrients(kcal: 700, proteinG: 40)
        XCTAssertEqual(profile.otherMeals(diaryAverage: average, loggedDays: 3), profile.otherMealsStart)
        XCTAssertEqual(profile.otherMeals(diaryAverage: average, loggedDays: 7), average)
        XCTAssertEqual(profile.otherMeals(diaryAverage: nil, loggedDays: 10), profile.otherMealsStart)
    }

    func testWeekPlanPromptContainsBudgetAndExampleParses() throws {
        var profile = KitchenProfile()
        profile.dislikes = ["Rosenkohl"]
        let existing = [Recipe(key: "chili", title: "Chili", servings: 4, ingredients: [RecipeIngredient(name: "Bohnen", grams: 400)])]
        let prompt = ClaudePrompt.weekPlan(profile: profile, weekStart: day(2026, 12, 7), dailyTarget: Nutrients(kcal: 2_200, proteinG: 150),
                                           otherMeals: Nutrients(kcal: 600, proteinG: 35), weightKg: 94, existing: existing, calendar: berlin)
        XCTAssertTrue(prompt.contains("2026-12-07 bis 2026-12-13"))
        XCTAssertTrue(prompt.contains("ca. 1600 kcal und 115 g Eiweiß"), prompt)
        XCTAssertTrue(prompt.contains("Rosenkohl"))
        XCTAssertTrue(prompt.contains("chili (Chili)"))
        XCTAssertTrue(prompt.contains("Morton"))

        // Das Beispiel im Text muss selbst importierbar sein.
        let preview = try RecipeImport.parse(ClaudePrompt.example(withPlan: true), existing: [], now: now, calendar: berlin)
        XCTAssertEqual(preview.newRecipes.count, 1)
        XCTAssertEqual(preview.weekPlan?.meals.count, 1)
        XCTAssertTrue(ClaudePrompt.recipe(profile: profile, existing: []).contains("gesundheitsapp-import"))
    }
}

