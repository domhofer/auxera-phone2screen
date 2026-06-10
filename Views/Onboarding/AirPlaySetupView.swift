import AppKit
import SwiftUI

struct AirPlaySetupView: View {
    let computerName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Start Screen Mirroring")
                .font(.system(size: 28, weight: .semibold))

            Text("Open Control Center on your iPhone, tap Screen Mirroring, and select this Mac.")
                .font(.title3)
                .foregroundStyle(.secondary)

            setupCard
        }
        .padding(32)
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Target Mac")
                .font(.headline)
            Text(computerName)
                .font(.title2.weight(.medium))
            Text("Once AirPlay is available, the mirrored screen will appear in the main app view.")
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
