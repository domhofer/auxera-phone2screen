import AppKit
import SwiftUI

struct SettingsPathMockupView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsRow(title: "Settings", detail: "Apple ID, iCloud, Family Sharing", isHighlighted: false)
            settingsRow(title: "Accessibility", detail: "Vision, Motor, Hearing", isHighlighted: false, leadingInset: 18)
            settingsRow(title: "Touch", detail: "Tap, Swipe, AssistiveTouch", isHighlighted: false, leadingInset: 36)
            settingsRow(title: "AssistiveTouch", detail: "On", isHighlighted: true, leadingInset: 54, showsToggle: true)
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )
        )
    }

    private func settingsRow(
        title: String,
        detail: String,
        isHighlighted: Bool,
        leadingInset: CGFloat = 0,
        showsToggle: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if showsToggle {
                Toggle("", isOn: .constant(true))
                    .labelsHidden()
                    .toggleStyle(.switch)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .padding(.leading, leadingInset)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isHighlighted ? Color.accentColor.opacity(0.12) : Color(nsColor: .windowBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(isHighlighted ? Color.accentColor : Color.primary.opacity(0.05), lineWidth: isHighlighted ? 1.5 : 1)
                )
        )
    }
}
