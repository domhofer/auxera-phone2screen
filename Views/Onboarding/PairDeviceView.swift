import AppKit
import SwiftUI

struct PairDeviceView: View {
    let computerName: String
    let pairingPhase: BluetoothPairingPhase
    let bluetoothStatusText: String
    let onPrepareBluetooth: () -> Void
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        SetupWizardView(
            stepIndex: 2,
            stepCount: 5,
            title: "Pair Phone2Screen on iPhone",
            subtitle: "There is no iPhone app. The Mac advertises a Bluetooth mouse named P2Screen (Phone2Screen).",
            isHeroTitle: false,
            showsBack: true,
            backTitle: "Back",
            continueTitle: "Continue",
            onBack: onBack,
            onContinue: onContinue
        ) {
            VStack(alignment: .leading, spacing: 24) {
                connectionIllustration

                VStack(alignment: .leading, spacing: 8) {
                    Text("On your iPhone")
                        .font(.callout.weight(.semibold))

                    Text("Settings → Bluetooth → tap P2Screen under Other Devices")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Text("If pairing times out: tap (i) next to P2Screen → Forget This Device, quit and reopen Phone2Screen on the Mac, then try again.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Text("Do not pair from the Mac's Bluetooth settings, and do not look for \(computerName) on the iPhone.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                StatusChecklistView(items: statusItems)

                Text(bluetoothStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack {
                    Button("Prepare Bluetooth") {
                        onPrepareBluetooth()
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer()
                }
            }
        }
        .onAppear {
            onPrepareBluetooth()
        }
    }

    private var statusItems: [StatusChecklistItem] {
        BluetoothPairingPhase.allCases.map { phase in
            StatusChecklistItem(
                title: phase.title,
                detail: phase == .waitingForIPhone ? "Open Bluetooth on iPhone" : nil,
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
                        subtitle: "Advertises Phone2Screen",
                        systemImage: "laptopcomputer",
                        colors: [.blue, .teal]
                    )

                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.accentColor)

                    deviceCard(
                        title: "iPhone",
                        subtitle: "Settings → Bluetooth",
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