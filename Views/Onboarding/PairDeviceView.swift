import AppKit
import SwiftUI

struct PairDeviceView: View {
    let computerName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Pair your iPhone")
                .font(.system(size: 28, weight: .semibold))

            Text("Open Bluetooth settings on your iPhone and connect to this Mac.")
                .font(.title3)
                .foregroundStyle(.secondary)

            setupCard
        }
        .padding(32)
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Available computer")
                .font(.headline)
            Text(computerName)
                .font(.title2.weight(.medium))
            Text("Use this name when pairing from the iPhone Bluetooth screen.")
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
