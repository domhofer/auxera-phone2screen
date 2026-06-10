import AppKit
import SwiftUI

struct MirrorScreenView: View {
    @ObservedObject var viewModel: MirrorViewModel

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Text("Mirror Screen")
                    .font(.largeTitle.weight(.semibold))
                Text("Placeholder shell for the future AirPlay, Bluetooth HID, and AssistiveTouch pipeline.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            IPhoneFrameView(
                bluetoothStatus: viewModel.bluetoothStatus,
                assistiveTouchStatus: viewModel.assistiveTouchStatus,
                airPlayStatus: viewModel.airPlayStatus,
                onTap: { location, size in
                    viewModel.handleTap(at: location, in: size)
                },
                onDrag: { start, current, size in
                    viewModel.handleDrag(start: start, current: current, in: size)
                }
            )
            .frame(maxWidth: 380)

            HStack(spacing: 12) {
                Button("Reconnect") {
                    viewModel.reconnectTapped()
                }
                .buttonStyle(.borderedProminent)

                Button("Instructions") {
                    viewModel.instructionsTapped()
                }
                .buttonStyle(.bordered)

                Button("GitHub") {
                    viewModel.gitHubTapped()
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color.accentColor.opacity(0.08),
                    Color(nsColor: .windowBackgroundColor)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
        .onAppear {
            viewModel.onAppear()
        }
        .onDisappear {
            viewModel.onDisappear()
        }
    }
}
