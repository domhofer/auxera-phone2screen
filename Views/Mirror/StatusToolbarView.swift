import AppKit
import SwiftUI

struct StatusToolbarView: View {
    let title: String
    let statusText: String
    let statusColor: Color

    var body: some View {
        HStack(spacing: 16) {
            trafficLights

            Spacer(minLength: 16)

            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)

            Spacer(minLength: 16)

            statusPill
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.06), radius: 18, x: 0, y: 8)
        )
    }

    private var trafficLights: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(red: 0.98, green: 0.37, blue: 0.33))
                .frame(width: 11, height: 11)
            Circle()
                .fill(Color(red: 0.98, green: 0.75, blue: 0.18))
                .frame(width: 11, height: 11)
            Circle()
                .fill(Color(red: 0.20, green: 0.84, blue: 0.38))
                .frame(width: 11, height: 11)
        }
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(statusText)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule(style: .continuous)
                .fill(statusColor.opacity(0.12))
        )
    }
}
