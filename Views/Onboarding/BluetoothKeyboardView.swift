import SwiftUI

struct BluetoothKeyboardView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Use your Mac keyboard")
                .font(.system(size: 28, weight: .semibold))

            Text("Phone2Screen uses Bluetooth keyboard support built into iOS.")
                .font(.title3)
                .foregroundStyle(.secondary)

            infoCard
        }
        .padding(32)
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What this enables")
                .font(.headline)
            Text("Text input, shortcuts, and navigation will be routed through the Bluetooth HID layer once the implementation is ready.")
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
