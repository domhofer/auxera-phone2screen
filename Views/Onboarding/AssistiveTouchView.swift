import AppKit
import SwiftUI

struct AssistiveTouchView: View {
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        SetupWizardView(
            stepIndex: 4,
            stepCount: 5,
            title: "Enable Pointer Control",
            subtitle: "Required for mouse and trackpad control.",
            isHeroTitle: false,
            showsBack: true,
            backTitle: "Back",
            continueTitle: "Continue",
            onBack: onBack,
            onContinue: onContinue
        ) {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPathMockupView()

                Text("Required for mouse and trackpad control.")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
