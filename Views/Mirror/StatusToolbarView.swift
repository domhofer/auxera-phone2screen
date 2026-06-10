import SwiftUI

struct StatusToolbarView: View {
    let bluetoothStatus: ConnectionStatus
    let assistiveTouchStatus: ConnectionStatus
    let airPlayStatus: ConnectionStatus

    var body: some View {
        HStack(spacing: 8) {
            statusPill(title: "Bluetooth", status: bluetoothStatus)
            statusPill(title: "AssistiveTouch", status: assistiveTouchStatus)
            statusPill(title: "AirPlay", status: airPlayStatus)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusPill(title: String, status: ConnectionStatus) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(status.tint)
                .frame(width: 7, height: 7)
            Text(title)
                .font(.caption.weight(.semibold))
            Text(status.displayName)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule(style: .continuous)
                .fill(status.backgroundTint)
        )
    }
}
