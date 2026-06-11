import AppKit
import SwiftUI

struct ControlCenterMockupView: View {
    let targetName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            topStrip

            HStack(spacing: 14) {
                quickTile(symbol: "wifi", title: "Wi-Fi", subtitle: "On")
                quickTile(symbol: "antenna.radiowaves.left.and.right", title: "Bluetooth", subtitle: "On")
            }

            highlightTile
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

    private var topStrip: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Control Center")
                    .font(.headline)
                Text("Use Screen Mirroring to pick the Phone2Screen receiver.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    private func quickTile(symbol: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 18, height: 18)
            Text(title)
                .font(.caption.weight(.semibold))
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
    }

    private var highlightTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "display")
                    .font(.system(size: 18, weight: .semibold))
                Text("Screen Mirroring")
                    .font(.headline)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Text(targetName)
                .font(.callout.weight(.semibold))

            Text("Tap to select Phone2Screen and begin mirroring.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.accentColor.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 1.5)
                )
        )
    }
}
