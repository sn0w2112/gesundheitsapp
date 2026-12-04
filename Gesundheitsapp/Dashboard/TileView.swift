import SwiftUI
import HealthCore

struct TileView: View {
    let tile: DashboardTile
    var actionTitle: String?
    var action: (() -> Void)?

    @State private var showsExplanation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: tile.symbol)
                    .foregroundStyle(tile.status.color)
                Text(tile.title)
                    .font(.headline)
                Spacer()
                if let explanation = tile.explanation {
                    Button {
                        showsExplanation = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Warum?")
                    .accessibilityLabel("Begründung anzeigen")
                    .popover(isPresented: $showsExplanation, arrowEdge: .bottom) {
                        ExplanationView(title: tile.title, explanation: explanation)
                    }
                }
                Circle()
                    .fill(tile.status.color)
                    .frame(width: 10, height: 10)
                    .accessibilityLabel(tile.status.accessibilityText)
            }

            Text(tile.value)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            if let progress = tile.progress {
                ProgressView(value: progress)
                    .tint(tile.status.color)
            }

            Text(tile.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(tile.status.color.opacity(tile.status == .neutral ? 0 : 0.35), lineWidth: 1)
        )
    }
}

extension TileStatus {
    var color: Color {
        switch self {
        case .good: return .green
        case .caution: return .orange
        case .alert: return .red
        case .mild: return .yellow
        case .neutral: return .secondary
        }
    }

    var accessibilityText: String {
        switch self {
        case .good: return "Im Ziel"
        case .caution: return "Achtung"
        case .alert: return "Deutlich daneben"
        case .mild: return "Leichter Hinweis"
        case .neutral: return "Keine Bewertung"
        }
    }
}

/// Begründung einer Kachel: Regel, einzelne Prüfungen mit Quelle, Hinweise.
struct ExplanationView: View {
    let title: String
    let explanation: TileExplanation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.headline)
                Text(explanation.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !explanation.lines.isEmpty {
                    Divider()
                    ForEach(explanation.lines) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle()
                                .fill(line.status.color)
                                .frame(width: 9, height: 9)
                                .accessibilityLabel(line.status.accessibilityText)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(line.title).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text(line.value)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.trailing)
                                }
                                Text(line.text)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let source = line.source {
                                    Text(source)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }

                if !explanation.notes.isEmpty {
                    Divider()
                    ForEach(explanation.notes, id: \.self) { note in
                        Label(note, systemImage: "info.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .textSelection(.enabled)
        }
        .frame(width: 420)
        .frame(maxHeight: 560)
    }
}
