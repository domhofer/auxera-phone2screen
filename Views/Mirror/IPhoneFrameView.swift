import AppKit
import SwiftUI

struct IPhoneFrameView: View {
    let bluetoothStatus: ConnectionStatus
    let assistiveTouchStatus: ConnectionStatus
    let airPlayStatus: ConnectionStatus
    let onTap: (CGPoint, CGSize) -> Void
    let onDrag: (CGPoint, CGPoint, CGSize) -> Void

    @State private var dragStart: CGPoint?
    @State private var didDrag = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size

            ZStack {
                RoundedRectangle(cornerRadius: 54, style: .continuous)
                    .fill(Color.black)

                RoundedRectangle(cornerRadius: 44, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay {
                        VStack(spacing: 20) {
                            StatusToolbarView(
                                bluetoothStatus: bluetoothStatus,
                                assistiveTouchStatus: assistiveTouchStatus,
                                airPlayStatus: airPlayStatus
                            )

                            Spacer(minLength: 0)

                            VStack(spacing: 14) {
                                Image(systemName: "rectangle.on.rectangle")
                                    .font(.system(size: 34, weight: .semibold))
                                    .foregroundStyle(.secondary)

                                Text("Waiting for AirPlay...")
                                    .font(.title3.weight(.semibold))

                                Text("Mirror screen output will appear here once the placeholder AirPlay flow is ready.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 240)
                            }
                            .padding(.horizontal, 16)

                            Spacer(minLength: 0)
                        }
                        .padding(24)
                    }
                    .padding(10)
            }
            .contentShape(RoundedRectangle(cornerRadius: 54, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if dragStart == nil {
                            dragStart = value.startLocation
                            didDrag = false
                        }

                        guard let start = dragStart else { return }

                        let deltaX = value.location.x - start.x
                        let deltaY = value.location.y - start.y
                        let movement = hypot(deltaX, deltaY)

                        if movement > 2 {
                            didDrag = true
                            onDrag(start, value.location, size)
                        }
                    }
                    .onEnded { value in
                        defer {
                            dragStart = nil
                            didDrag = false
                        }

                        guard !didDrag else { return }
                        onTap(value.location, size)
                    }
            )
        }
        .aspectRatio(393.0 / 852.0, contentMode: .fit)
        .frame(maxHeight: 620)
    }
}
