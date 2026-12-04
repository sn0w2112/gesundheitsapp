import SwiftUI
import SwiftData
import HealthCore

/// Wochenplan: Mittag und Abend je Tag, Portionen anpassbar, Tagesbilanz gegen das Ziel (±10 % kcal, Eiweiß).
struct WeekPlanView: View {
    let planRecords: [WeekPlanRecord]
    let recipes: [Recipe]
    let profile: KitchenProfile
    let nutrition: KitchenNutrition

    @Environment(\.modelContext) private var modelContext
    @State private var selectedStart: Date?

    private var record: WeekPlanRecord? {
        planRecords.first { $0.startDate == selectedStart } ?? planRecords.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let record, let plan = record.plan {
                    header(plan)
                    let checks = nutrition.dailyTarget.map {
                        PlanDayCheck.check(plan: plan, recipes: recipes, target: $0, otherMeals: nutrition.otherMeals, lookup: nutrition.lookup)
                    }
                    ForEach(Array(plan.days().enumerated()), id: \.offset) { index, day in
                        dayCard(day: day, plan: plan, record: record, check: checks?[index])
                    }
                    Text("Bilanz: geplantes Mittag + Abend (deine Portion) + Frühstück/Snacks (\(Int(nutrition.otherMeals.kcal.rounded())) kcal). Ziel ±10 % kcal und Eiweiß ≈ 1,6 g/kg (Morton et al. 2018).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ContentUnavailableView(
                        "Noch kein Wochenplan",
                        systemImage: "calendar",
                        description: Text("„Text für Claude → Wochenplan anfragen“ kopiert die Anfrage. Claudes Antwort dann über „Importieren“ einlesen.")
                    )
                }
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }

    private func header(_ plan: WeekPlan) -> some View {
        HStack {
            Text("Woche ab \(plan.startDate.formatted(date: .long, time: .omitted))").font(.title2.weight(.semibold))
            Spacer()
            if planRecords.count > 1 {
                Picker("Woche", selection: Binding(get: { record?.startDate ?? plan.startDate }, set: { selectedStart = $0 })) {
                    ForEach(planRecords) { Text($0.startDate.formatted(date: .abbreviated, time: .omitted)).tag($0.startDate) }
                }
                .fixedSize()
            }
        }
    }

    private func dayCard(day: Date, plan: WeekPlan, record: WeekPlanRecord, check: PlanDayCheck?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(day.formatted(.dateTime.weekday(.wide).day().month())).font(.headline)
                Spacer()
                if let check {
                    Label(check.summary, systemImage: check.isOK ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(check.isOK ? .green : .orange)
                }
            }
            ForEach(MealSlot.allCases, id: \.self) { slot in
                if let meal = plan.meal(on: day, slot: slot) {
                    mealRow(meal, record: record)
                } else {
                    Text("\(slot.displayName): –").foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private func mealRow(_ meal: PlannedMeal, record: WeekPlanRecord) -> some View {
        let recipe = recipes.first { $0.id == meal.recipeID }
        let portions = meal.portions(profile: profile)
        return HStack(alignment: .firstTextBaseline) {
            Text(meal.slot.displayName).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe?.title ?? "Rezept fehlt")
                let mine = meal.myPortionG ?? recipe?.effectivePortionWeightG
                if let mine {
                    Text("Deine Portion: \(Int(mine.rounded())) g").font(.caption).foregroundStyle(.secondary)
                }
                if let note = meal.note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Stepper(value: Binding(get: { portions }, set: { update(meal, in: record, portions: $0) }), in: 0.5...12, step: 0.5) {
                Text("\(ShoppingList.formatAmount(portions)) Port.").monospacedDigit()
            }
            .fixedSize()
        }
    }

    private func update(_ meal: PlannedMeal, in record: WeekPlanRecord, portions: Double) {
        guard var plan = record.plan, let index = plan.meals.firstIndex(where: { $0.id == meal.id }) else { return }
        plan.meals[index].portions = portions
        record.store(plan)
        try? modelContext.save()
    }
}
