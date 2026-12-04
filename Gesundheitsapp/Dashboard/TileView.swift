import SwiftUI
import HealthCore

struct TileView: View {
    let tile: DashboardTile
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: tile.symbol)
                    .foregroundStyle(tile.status.color)
                Text(tile.title)
                    .font(.headline)
                Spacer()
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
        case .neutral: return .secondary
        }
    }

    var accessibilityText: String {
        switch self {
        case .good: return "Im Ziel"
        case .caution: return "Achtung"
        case .alert: return "Deutlich daneben"
        case .neutral: return "Keine Bewertung"
        }
    }
}
