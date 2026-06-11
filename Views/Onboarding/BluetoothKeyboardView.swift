import AppKit
import SwiftUI

struct BluetoothKeyboardView: View {
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        SetupWizardView(
            stepIndex: 3,
            stepCount: 5,
            title: "Use your Mac Keyboard",
            subtitle: "Phone2Screen uses the Bluetooth keyboard support built into iPhone.",
            isHeroTitle: false,
            showsBack: true,
            backTitle: "Back",
            continueTitle: "Continue",
            onBack: onBack,
            onContinue: onContinue
        ) {
            VStack(alignment: .leading, spacing: 24) {
                keyboardIllustration

                StatusChecklistView(items: checklistItems)
            }
        }
    }

    private var checklistItems: [StatusChecklistItem] {
        [
            StatusChecklistItem(title: "Bluetooth connected", detail: nil, state: .complete),
            StatusChecklistItem(title: "Keyboard detected", detail: nil, state: .complete),
            StatusChecklistItem(title: "Ready to type", detail: nil, state: .complete)
        ]
    }

    private var keyboardIllustration: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(nsColor: .controlBackgroundColor),
                        Color.accentColor.opacity(0.08)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                HStack(spacing: 20) {
                    KeyboardMockup()

                    IPhoneFrameView()
                        .frame(width: 120)
                }
                .padding(20)
            }
            .frame(height: 260)
    }
}

private struct KeyboardMockup: View {
    private let rows: [[String]] = [
        ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"],
        ["A", "S", "D", "F", "G", "H", "J", "K", "L"],
        ["Z", "X", "C", "V", "B", "N", "M"]
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mac keyboard")
                .font(.callout.weight(.semibold))

            VStack(spacing: 7) {
                ForEach(rows.indices, id: \.self) { rowIndex in
                    HStack(spacing: 6) {
                        ForEach(rows[rowIndex], id: \.self) { key in
                            keyCapsule(key)
                        }
                    }
                }

                HStack(spacing: 6) {
                    keyCapsule("space")
                        .frame(maxWidth: .infinity)
                    keyCapsule("return")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func keyCapsule(_ title: String) -> some View {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.78))
                .frame(minWidth: 22, minHeight: 34)
                .padding(.horizontal, title.count > 6 ? 16 : 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
    }
}
