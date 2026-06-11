import SwiftUI

enum StatusChecklistItemState {
    case inactive
    case highlighted
    case complete

    var tint: Color {
        switch self {
        case .inactive:
            return .secondary
        case .highlighted:
            return .accentColor
        case .complete:
            return .green
        }
    }

    var backgroundTint: Color {
        tint.opacity(0.12)
    }
}

struct StatusChecklistItem: Identifiable {
    let id = UUID()
    let title: String
    let detail: String?
    let state: StatusChecklistItemState
}

struct StatusChecklistView: View {
    let items: [StatusChecklistItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(items) { item in
                HStack(alignment: .top, spacing: 12) {
                    itemIndicator(for: item.state)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.primary)

                        if let detail = item.detail {
                            Text(detail)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(item.state.backgroundTint)
                )
            }
        }
    }

    @ViewBuilder
    private func itemIndicator(for state: StatusChecklistItemState) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(state.tint.opacity(0.16))
                .frame(width: 24, height: 24)

            if state == .complete {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(state.tint)
            } else {
                Circle()
                    .fill(state.tint)
                    .frame(width: 8, height: 8)
            }
        }
        .padding(.top, 1)
    }
}
