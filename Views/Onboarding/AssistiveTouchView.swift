import AppKit
import SwiftUI

struct AssistiveTouchView: View {
    let onBack: () -> Void
    let onMarkComplete: () -> Void
    let onContinue: () -> Void

    var body: some View {
        SetupWizardView(
            stepIndex: 4,
            stepCount: 5,
            title: "Enable Pointer Control",
            subtitle: "AssistiveTouch turns the Mac BLE mouse into iPhone touch input.",
            isHeroTitle: false,
            showsBack: true,
            backTitle: "Back",
            continueTitle: "Continue",
            onBack: onBack,
            onContinue: onContinue
        ) {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPathMockupView()

                VStack(alignment: .leading, spacing: 8) {
                    Text("On your iPhone")
                        .font(.callout.weight(.semibold))

                    Text("Settings → Accessibility → Touch → AssistiveTouch → On")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Text("Then: AssistiveTouch → Geräte → Bluetooth-Geräte → P2Screen")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Text("A grey pointer must appear on the iPhone before mirror taps work.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Button("I've enabled AssistiveTouch") {
                    onMarkComplete()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}