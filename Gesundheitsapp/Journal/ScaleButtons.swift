import SwiftUI

/// Reihe von Zahlenknöpfen für schnelle Skalen-Eingaben (Hooper 1–7, RPE 1–10, Getränke 0–10).
struct ScaleButtons: View {
    let values: ClosedRange<Int>
    let selected: Int?
    var tint: (Int) -> Color = { _ in .accentColor }
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(values), id: \.self) { value in
                Button {
                    onSelect(value)
                } label: {
                    Text("\(value)")
                        .font(.body.monospacedDigit().weight(value == selected ? .bold : .regular))
                        .frame(minWidth: 22)
                }
                .buttonStyle(.bordered)
                .tint(value == selected ? tint(value) : .secondary)
                .accessibilityAddTraits(value == selected ? .isSelected : [])
            }
        }
    }
}

/// Ja/Nein-Auswahl, die „noch nicht beantwortet“ (nil) kennt.
struct YesNoButtons: View {
    let selected: Bool?
    let onSelect: (Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach([true, false], id: \.self) { value in
                Button(value ? "Ja" : "Nein") { onSelect(value) }
                    .buttonStyle(.bordered)
                    .tint(selected == value ? .accentColor : .secondary)
                    .fontWeight(selected == value ? .bold : .regular)
            }
        }
    }
}

extension Color {
    /// Grün → Orange → Rot für Skalen, bei denen „höher = schlechter“ gilt.
    static func burden(_ value: Int, alertFrom alert: Int, cautionFrom caution: Int) -> Color {
        if value >= alert { return .red }
        if value >= caution { return .orange }
        return .green
    }
}
