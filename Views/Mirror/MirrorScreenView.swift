import AppKit
import Foundation
import SwiftUI

struct MirrorScreenView: View {
    @ObservedObject var viewModel: MirrorViewModel
    @State private var showDiagnostics = false

    private let githubURL = URL(string: "https://github.com/auxera-ai/auxera-phone2screen")!

    var body: some View {
        VStack(spacing: 18) {
            StatusToolbarView(
                title: "Phone2Screen",
                statusText: statusPillText,
                statusColor: statusPillColor
            )

            VStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showDiagnostics.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Diagnostics")
                        Image(systemName: showDiagnostics ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.callout.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                if showDiagnostics {
                    VStack(alignment: .leading, spacing: 14) {
                        StatusChecklistView(items: detailsItems)

                        diagnosticsCard

                        if viewModel.bluetoothStatus == .connected,
                           viewModel.assistiveTouchStatus != .connected {
                            Button("Grey pointer visible on iPhone") {
                                viewModel.confirmPointerDeviceConnected()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .frame(maxWidth: 780, alignment: .leading)

            IPhoneFrameView(
                latestFrame: viewModel.receiverLatestFrame,
                placeholderCaption: "Waiting for Screen Mirroring…",
                onTap: { location, frame in
                    viewModel.handleTap(at: location, in: frame)
                },
                onDragStart: { location, frame in
                    viewModel.handleDragStart(at: location, in: frame)
                },
                onDragUpdate: { start, current, frame in
                    viewModel.handleDragUpdate(start: start, current: current, in: frame)
                },
                onDragEnd: { start, end, frame in
                    viewModel.handleDragEnd(start: start, end: end, in: frame)
                },
                onMouseDelta: { deltaX, deltaY, frame in
                    viewModel.handleMouseDelta(deltaX: deltaX, deltaY: deltaY, in: frame)
                }
            )
            .frame(maxWidth: 440)

            HStack(spacing: 12) {
                Button("Reconnect") {
                    viewModel.reconnectTapped()
                }
                .buttonStyle(.borderedProminent)

                Button("Receiver Notes") {
                    viewModel.instructionsTapped()
                }
                .buttonStyle(.bordered)

                Link("GitHub", destination: githubURL)
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        .background(
            KeyboardEventCaptureView(
                onKeyDown: { event in
                    viewModel.handleKeyEvent(event)
                },
                onScrollWheel: { event in
                    viewModel.handleScroll(event)
                }
            )
            .frame(width: 1, height: 1)
            .opacity(0.01)
        )
        .onAppear {
            viewModel.onAppear()
        }
    }

    private var detailsItems: [StatusChecklistItem] {
        [
            StatusChecklistItem(
                title: "Bluetooth (Mac HID)",
                detail: viewModel.bluetoothPhaseDescription,
                state: checklistState(for: viewModel.bluetoothStatus)
            ),
            StatusChecklistItem(
                title: "AssistiveTouch Pointer",
                detail: viewModel.assistiveTouchPhaseDescription,
                state: checklistState(for: viewModel.assistiveTouchStatus)
            ),
            StatusChecklistItem(
                title: "Screen Mirroring",
                detail: viewModel.receiverAdvertisedName.isEmpty ? "Advertising receiver" : viewModel.receiverAdvertisedName,
                state: checklistState(for: viewModel.receiverStatus)
            )
        ]
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Receiver Log")
                    .font(.callout.weight(.semibold))
                Spacer()
                Text("UxPlay + ffmpeg")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(viewModel.receiverDiagnostics.suffix(12).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if viewModel.receiverDiagnostics.isEmpty {
                    Text("Waiting for receiver advertisement logs...")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )
        )
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .windowBackgroundColor),
                Color.accentColor.opacity(0.06),
                Color(nsColor: .windowBackgroundColor)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var statusPillText: String {
        switch viewModel.receiverStatus {
        case .failed:
            return "Needs Attention"
        case .connected:
            return "Mirroring"
        case .connecting:
            return "Connecting"
        case .waiting:
            return "Waiting for iPhone"
        default:
            return "Ready"
        }
    }

    private var statusPillColor: Color {
        switch viewModel.receiverStatus {
        case .failed:
            return .red
        case .connected:
            return .green
        case .connecting:
            return .blue
        case .waiting:
            return .orange
        default:
            return .secondary
        }
    }

    private func checklistState(for status: ConnectionStatus) -> StatusChecklistItemState {
        switch status {
        case .connected:
            return .complete
        case .connecting, .waiting:
            return .highlighted
        case .idle, .unavailable, .failed:
            return .inactive
        }
    }
}
