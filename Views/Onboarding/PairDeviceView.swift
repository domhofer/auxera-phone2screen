import AppKit
import SwiftUI

struct PairDeviceView: View {
    let computerName: String
    let pairingPhase: BluetoothPairingPhase
    let onPrepareBluetooth: () -> Void
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        SetupWizardView(
            stepIndex: 2,
            stepCount: 5,
            title: "Pair your iPhone",
            subtitle: "Connect your iPhone to this Mac using Bluetooth.",
            isHeroTitle: false,
            showsBack: true,
            backTitle: "Back",
            continueTitle: "Continue",
            onBack: onBack,
            onContinue: onContinue
        ) {
            VStack(alignment: .leading, spacing: 24) {
                connectionIllustration

                StatusChecklistView(items: statusItems)

                HStack {
                    Button("Prepare Bluetooth") {
                        onPrepareBluetooth()
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer()
                }
            }
        }
    }

    private var statusItems: [StatusChecklistItem] {
        BluetoothPairingPhase.allCases.map { phase in
            StatusChecklistItem(
                title: phase.title,
                detail: phase == .waitingForIPhone ? "Open Bluetooth Settings on iPhone" : nil,
                state: state(for: phase)
            )
        }
    }

    private func state(for phase: BluetoothPairingPhase) -> StatusChecklistItemState {
        if phase == pairingPhase {
            return .highlighted
        }

        if let currentIndex = BluetoothPairingPhase.allCases.firstIndex(of: pairingPhase),
           let itemIndex = BluetoothPairingPhase.allCases.firstIndex(of: phase),
           itemIndex < currentIndex {
            return .complete
        }

        return .inactive
    }

    private var connectionIllustration: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(nsColor: .controlBackgroundColor),
                        Color.accentColor.opacity(0.10)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                HStack(spacing: 18) {
                    deviceCard(
                        title: "Mac",
                        subtitle: computerName,
                        systemImage: "laptopcomputer",
                        colors: [.blue, .teal]
                    )

                    Image(systemName: "arrow.right")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.accentColor)

                    deviceCard(
                        title: "iPhone",
                        subtitle: "Bluetooth Pairing",
                        systemImage: "iphone.gen1",
                        colors: [.gray, .black]
                    )
                }
                .padding(20)
            }
            .frame(height: 180)
    }

    private func deviceCard(title: String, subtitle: String, systemImage: String, colors: [Color]) -> some View {
        VStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 90, height: 104)
                .overlay {
                    Image(systemName: systemImage)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }

            VStack(spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 128)
        }
    }
}
