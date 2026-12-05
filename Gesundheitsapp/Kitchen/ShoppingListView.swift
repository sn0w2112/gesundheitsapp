import SwiftUI
import SwiftData
import HealthCore

/// Einkaufsliste des aktuellen Wochenplans, nach Abteilungen. Abhaken wird beim Plan gespeichert.
struct ShoppingListView: View {
    let planRecord: WeekPlanRecord?
    let recipes: [Recipe]
    let profile: KitchenProfile

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        if let planRecord, let plan = planRecord.plan {
            let list = ShoppingList.build(plan: plan, recipes: recipes, profile: profile)
            let checked = Set(planRecord.checkedItems)
            List {
                Section {
                    HStack {
                        Text("Woche ab \(plan.startDate.formatted(date: .long, time: .omitted))").font(.headline)
                        Spacer()
                        Button("Offene kopieren") { Clipboard.write(list.plainText(checked: checked)) }
                        if !checked.isEmpty {
                            Button("Häkchen zurücksetzen") { setChecked([], in: planRecord) }
                        }
                    }
                }
                ForEach(list.sections) { section in
                    Section(section.category.displayName) {
                        ForEach(section.items) { item in
                            row(item, checked: checked.contains(item.id), record: planRecord)
                        }
                    }
                }
                if !list.pantry.isEmpty {
                    Section("Vorrat prüfen") {
                        ForEach(list.pantry) { item in
                            row(item, checked: checked.contains(item.id), record: planRecord)
                        }
                    }
                }
            }
            .frame(maxWidth: 760)
        } else {
            ContentUnavailableView("Keine Einkaufsliste", systemImage: "cart",
                                   description: Text("Die Liste entsteht aus dem Wochenplan."))
        }
    }

    private func row(_ item: ShoppingList.Item, checked: Bool, record: WeekPlanRecord) -> some View {
        Button {
            var set = Set(record.checkedItems)
            if checked { set.remove(item.id) } else { set.insert(item.id) }
            setChecked(set, in: record)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).strikethrough(checked)
                    Text(item.recipes.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(item.amountText).monospacedDigit().foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func setChecked(_ items: Set<String>, in record: WeekPlanRecord) {
        record.checkedItems = items.sorted()
        try? modelContext.save()
    }
}
