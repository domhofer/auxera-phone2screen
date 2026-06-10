import SwiftUI

struct WelcomeView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Phone2Screen")
                .font(.system(size: 34, weight: .semibold, design: .default))

            Text("Mirror and control your iPhone from your Mac.")
                .font(.title3)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                BadgeChip(title: "No jailbreak")
                BadgeChip(title: "No iPhone app")
                BadgeChip(title: "Open source")
            }

            Text("This first pass is a UI shell only. The real Bluetooth HID, AirPlay, and AssistiveTouch plumbing will be wired in later.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(32)
    }
}

private struct BadgeChip: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
            )
    }
}
