import AppKit
import SwiftUI

struct AssistiveTouchView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Enable Pointer Control")
                .font(.system(size: 28, weight: .semibold))

            Text("Phone2Screen uses AssistiveTouch to translate mouse and trackpad input.")
                .font(.title3)
                .foregroundStyle(.secondary)

            pathCard
        }
        .padding(32)
    }

    private var pathCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Path")
                .font(.headline)
            Text("Settings > Accessibility > Touch > AssistiveTouch > On")
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
            Text("TODO: Later this screen will link to setup guidance and state checks.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}
