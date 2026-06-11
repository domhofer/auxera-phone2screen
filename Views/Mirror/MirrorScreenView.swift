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
        .onDisappear {
            viewModel.onDisappear()
        }
    }

    private var detailsItems: [StatusChecklistItem] {
        [
            StatusChecklistItem(
                title: "Bluetooth",
                detail: viewModel.bluetoothStatus.displayName,
                state: checklistState(for: viewModel.bluetoothStatus)
            ),
            StatusChecklistItem(
                title: "AssistiveTouch",
                detail: viewModel.assistiveTouchStatus.displayName,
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
                Text("Bonjour + listener socket")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(viewModel.receiverDiagnostics.suffix(8), id: \.self) { line in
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
        viewModel.receiverStatus == .failed ? "Needs Attention" : "Ready"
    }

    private var statusPillColor: Color {
        viewModel.receiverStatus == .failed ? .red : .green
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
