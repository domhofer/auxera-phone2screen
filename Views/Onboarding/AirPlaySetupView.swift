import AppKit
import SwiftUI

struct AirPlaySetupView: View {
    let targetName: String
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        SetupWizardView(
            stepIndex: 5,
            stepCount: 5,
            title: "Start Screen Mirroring",
            subtitle: "Open Control Center on your iPhone and select \(targetName) to begin mirroring.",
            isHeroTitle: false,
            showsBack: true,
            backTitle: "Back",
            continueTitle: "Continue",
            onBack: onBack,
            onContinue: onContinue
        ) {
            VStack(alignment: .leading, spacing: 24) {
                ControlCenterMockupView(targetName: targetName)

                VStack(alignment: .leading, spacing: 10) {
                    instructionRow(number: "1", text: "Swipe down from the top-right corner.")
                    instructionRow(number: "2", text: "Tap Screen Mirroring.")
                    instructionRow(number: "3", text: "Select \(targetName).")

                    Text("If Phone2Screen does not appear, make sure both devices are on the same Wi-Fi network and Bluetooth is enabled.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
            }
        }
    }

    private func instructionRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(Color.accentColor.opacity(0.12))
                )

            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
        }
    }
}
