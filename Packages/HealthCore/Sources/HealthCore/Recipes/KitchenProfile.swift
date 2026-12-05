import Foundation

/// Vorlieben für Rezepte und Wochenplan (Formular in der App). Wird als Text für Claude exportiert.
public struct KitchenProfile: Sendable, Equatable, Codable {
    public var adults: Int
    public var children: Int
    /// Portionsfaktor für ein Kind (Schätzwert, anpassbar).
    public var childPortionFactor: Double
    /// Standard je Mahlzeit: für den ganzen Haushalt kochen (sonst nur eine Portion für Sebastian).
    public var lunchForHousehold: Bool
    public var dinnerForHousehold: Bool
    /// Mittags als Box zum Mitnehmen (kalt oder aufwärmbar).
    public var lunchbox: Bool
    /// Genau passende Mengen kochen, keine Reste (Kür-Ziel).
    public var noLeftovers: Bool
    public var maxPrepMinutesWeekday: Int
    public var maxPrepMinutesWeekend: Int
    public var meatlessDaysPerWeek: Int
    public var fishPerWeek: Int
    public var likes: [String]
    public var dislikes: [String]
    public var allergies: [String]
    public var notes: String
    /// Startwert für Frühstück und Snacks pro Tag, bis das Ernährungstagebuch genug Tage hat.
    public var otherMealsStart: Nutrients

    public init(adults: Int = 2, children: Int = 0, childPortionFactor: Double = 0.5,
                lunchForHousehold: Bool = false, dinnerForHousehold: Bool = true, lunchbox: Bool = true,
                noLeftovers: Bool = true, maxPrepMinutesWeekday: Int = 30, maxPrepMinutesWeekend: Int = 60,
                meatlessDaysPerWeek: Int = 2, fishPerWeek: Int = 1, likes: [String] = [], dislikes: [String] = [],
                allergies: [String] = [], notes: String = "",
                otherMealsStart: Nutrients = Nutrients(kcal: 600, proteinG: 35)) {
        self.adults = adults
        self.children = children
        self.childPortionFactor = childPortionFactor
        self.lunchForHousehold = lunchForHousehold
        self.dinnerForHousehold = dinnerForHousehold
        self.lunchbox = lunchbox
        self.noLeftovers = noLeftovers
        self.maxPrepMinutesWeekday = maxPrepMinutesWeekday
        self.maxPrepMinutesWeekend = maxPrepMinutesWeekend
        self.meatlessDaysPerWeek = meatlessDaysPerWeek
        self.fishPerWeek = fishPerWeek
        self.likes = likes
        self.dislikes = dislikes
        self.allergies = allergies
        self.notes = notes
        self.otherMealsStart = otherMealsStart
    }

    public static let standard = KitchenProfile()

    /// Portionen für den ganzen Haushalt (Erwachsene + Kinder × Faktor).
    public var householdPortions: Double {
        Double(max(adults, 1)) + Double(max(children, 0)) * childPortionFactor
    }

    public func defaultPortions(for slot: MealSlot) -> Double {
        let household = slot == .lunch ? lunchForHousehold : dinnerForHousehold
        return household ? householdPortions : 1
    }

    /// Mindestanzahl Tage im Ernährungstagebuch, ab der der Durchschnitt den Startwert ersetzt.
    public static let minimumLoggedDays = 7

    /// Frühstück + Snacks pro Tag: Ø aus dem Tagebuch (letzte 14 Tage), sobald genug Tage erfasst sind, sonst Startwert.
    public func otherMeals(diaryAverage: Nutrients?, loggedDays: Int) -> Nutrients {
        guard let diaryAverage, loggedDays >= Self.minimumLoggedDays else { return otherMealsStart }
        return diaryAverage
    }
}

// MARK: - Texte für den Claude-Chat

/// Baut die Texte, die Sebastian in den Claude-Chat kopiert. Claude antwortet mit einer Importdatei.
public enum ClaudePrompt {
    /// Für ein Rezept aus Bild, Link oder Text.
    public static func recipe(profile: KitchenProfile, existing: [Recipe]) -> String {
        """
        Bitte wandle das angehängte Rezept (Bild, Link oder Text) in eine Importdatei für meine Gesundheitsapp um.
        Antworte nur mit dem JSON in einem Codeblock, ohne weiteren Text.

        Wichtig:
        - Mengen für die Portionszahl im Original lassen und in „servings“ angeben.
        - Jede Zutat mit „grams“ (Stück, EL usw. in Gramm schätzen; ml ≈ g).
        - „portionWeightG“ = geschätztes Gewicht einer fertigen Portion.
        - „perServing“ = deine Nährwertschätzung je Portion (kcal, Eiweiß, KH, Fett, Ballaststoffe).
        - Allergien/Unverträglichkeiten: \(list(profile.allergies)). Falls das Rezept davon etwas enthält, schreib es in „notes“.
        \(existingKeys(existing))
        \(schemaGuide)

        Beispiel:
        \(example(withPlan: false))
        """
    }

    /// Für einen Wochenplan mit passenden Rezepten.
    public static func weekPlan(profile: KitchenProfile, weekStart: Date, dailyTarget: Nutrients, otherMeals: Nutrients,
                                weightKg: Double?, existing: [Recipe], calendar: Calendar = .germanWeek) -> String {
        let budget = Nutrients(kcal: max(dailyTarget.kcal - otherMeals.kcal, 0), proteinG: max(dailyTarget.proteinG - otherMeals.proteinG, 0))
        let start = isoDate(weekStart, calendar: calendar)
        let end = isoDate(calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart, calendar: calendar)
        let lunchPortions = ShoppingList.formatAmount(profile.defaultPortions(for: .lunch))
        let dinnerPortions = ShoppingList.formatAmount(profile.defaultPortions(for: .dinner))
        return """
        Bitte erstelle einen Wochenplan (Mittag und Abend) für \(start) bis \(end) als Importdatei für meine Gesundheitsapp.
        Antworte nur mit dem JSON in einem Codeblock, ohne weiteren Text.

        Meine Zielwerte pro Tag:
        - \(Int(dailyTarget.kcal.rounded())) kcal (±10 %), Eiweiß mindestens \(Int(dailyTarget.proteinG.rounded())) g\(weightKg.map { " (≈ 1,6 g/kg bei \(GermanFormat.decimal($0)) kg, Morton et al. 2018)" } ?? "")
        - Frühstück und Snacks machen typisch \(Int(otherMeals.kcal.rounded())) kcal / \(Int(otherMeals.proteinG.rounded())) g Eiweiß aus.
        - Budget für meine Portionen Mittag + Abend zusammen: ca. \(Int(budget.kcal.rounded())) kcal und \(Int(budget.proteinG.rounded())) g Eiweiß pro Tag.

        Haushalt und Vorlieben:
        - \(profile.adults) Erwachsene, \(profile.children) Kinder (Kind ≈ \(ShoppingList.formatAmount(profile.childPortionFactor)) Portion). Rezepte familientauglich.
        - Mittag standardmäßig \(lunchPortions) Portion(en)\(profile.lunchbox ? ", als Mittagsbox zum Mitnehmen (kalt oder aufwärmbar)" : ""); Abend standardmäßig \(dinnerPortions) Portion(en).
        - Kochzeit: werktags höchstens \(profile.maxPrepMinutesWeekday) min, am Wochenende höchstens \(profile.maxPrepMinutesWeekend) min.
        - Fleischlose Tage pro Woche: \(profile.meatlessDaysPerWeek); Fisch pro Woche: \(profile.fishPerWeek).
        - Mag ich: \(list(profile.likes)). Mag ich nicht: \(list(profile.dislikes)). Allergien/Unverträglichkeiten: \(list(profile.allergies)).
        \(profile.noLeftovers ? "- Keine Reste: Mengen genau auf die Portionen planen." : "")
        \(profile.notes.isEmpty ? "" : "- Hinweise: \(profile.notes)")

        Für „myPortionG“ trage das Gewicht meiner Portion so ein, dass ich das Budget treffe; die übrigen Portionen bleiben normal groß.
        Abweichende Portionszahl je Mahlzeit in „portions“ angeben, sonst weglassen.
        Vorhandene Rezepte darfst du über ihren Kurznamen wiederverwenden, ohne sie erneut aufzuführen.
        \(existingKeys(existing))
        \(schemaGuide)

        Beispiel:
        \(example(withPlan: true))
        """
    }

    static let schemaGuide = """
    Format (JSON, Version 1):
    - "format": "gesundheitsapp-import", "version": 1
    - "recipes": Liste von Rezepten mit "key" (kurz, klein, Bindestriche), "title", "servings", "portionWeightG",
      "meals" (["lunch"], ["dinner"] oder beide), "prepMinutes", "tags", "ingredients", "steps", "sourceUrl", "notes", "perServing"
    - Zutat: "name", "amount", "unit", "grams" (Pflicht), "blsCode" (nur wenn sicher), "category", "optional", "pantry"
    - "category": produce, bakery, dairy, meatFish, dry, canned, frozen, spices, drinks, other
    - "pantry": true für Vorrat wie Salz, Pfeffer, Öl, Gewürze
    - "perServing": "kcal", "proteinG", "carbsG", "fatG", "fiberG"
    - "weekPlan": "startDate" (JJJJ-MM-TT) und "meals": Liste mit "date", "slot" ("lunch"/"dinner"), "recipe" (key), optional "portions", "myPortionG", "note"
    """

    static func example(withPlan: Bool) -> String {
        let plan = withPlan ? """
        ,
          "weekPlan": {
            "startDate": "2026-12-07",
            "meals": [
              { "date": "2026-12-07", "slot": "dinner", "recipe": "linsen-dal", "myPortionG": 450 }
            ]
          }
        """ : ""
        return """
        ```json
        {
          "format": "gesundheitsapp-import",
          "version": 1,
          "recipes": [
            {
              "key": "linsen-dal",
              "title": "Rote-Linsen-Dal mit Spinat",
              "servings": 4,
              "portionWeightG": 420,
              "meals": ["lunch", "dinner"],
              "prepMinutes": 30,
              "tags": ["vegetarisch"],
              "ingredients": [
                { "name": "Rote Linsen", "grams": 250, "category": "dry" },
                { "name": "Zwiebel", "amount": 1, "unit": "Stück", "grams": 80, "category": "produce" },
                { "name": "Olivenöl", "amount": 1, "unit": "EL", "grams": 10, "category": "spices", "pantry": true }
              ],
              "steps": ["Zwiebel würfeln und in Öl andünsten.", "Linsen mit 700 ml Wasser 15 min köcheln."],
              "perServing": { "kcal": 380, "proteinG": 19, "carbsG": 52, "fatG": 9, "fiberG": 10 }
            }
          ]\(plan)
        }
        ```
        """
    }

    private static func list(_ values: [String]) -> String {
        let cleaned = values.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return cleaned.isEmpty ? "keine Angabe" : cleaned.joined(separator: ", ")
    }

    private static func existingKeys(_ recipes: [Recipe]) -> String {
        guard !recipes.isEmpty else { return "" }
        let keys = recipes.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.title))" }
        return "Schon in der App (Kurznamen nicht neu vergeben): " + keys.joined(separator: ", ")
    }

    static func isoDate(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

