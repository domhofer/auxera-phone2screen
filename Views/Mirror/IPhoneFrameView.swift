import AppKit
import CoreGraphics
import SwiftUI

struct IPhoneFrameView: View {
    let latestFrame: CGImage?
    let placeholderCaption: String?
    let onTap: (CGPoint, CGRect) -> Void
    let onDragStart: (CGPoint, CGRect) -> Void
    let onDragUpdate: (CGPoint, CGPoint, CGRect) -> Void
    let onDragEnd: (CGPoint, CGPoint, CGRect) -> Void

    @State private var dragStart: CGPoint?
    @State private var didDrag = false

    init(
        latestFrame: CGImage? = nil,
        placeholderCaption: String? = nil,
        onTap: @escaping (CGPoint, CGRect) -> Void = { _, _ in },
        onDragStart: @escaping (CGPoint, CGRect) -> Void = { _, _ in },
        onDragUpdate: @escaping (CGPoint, CGPoint, CGRect) -> Void = { _, _, _ in },
        onDragEnd: @escaping (CGPoint, CGPoint, CGRect) -> Void = { _, _, _ in }
    ) {
        self.latestFrame = latestFrame
        self.placeholderCaption = placeholderCaption
        self.onTap = onTap
        self.onDragStart = onDragStart
        self.onDragUpdate = onDragUpdate
        self.onDragEnd = onDragEnd
    }

    var body: some View {
        GeometryReader { geometry in
            let frame = CGRect(origin: .zero, size: geometry.size)

            ZStack {
                RoundedRectangle(cornerRadius: 56, style: .continuous)
                    .fill(Color.black)
                    .shadow(color: .black.opacity(0.22), radius: 24, x: 0, y: 18)

                RoundedRectangle(cornerRadius: 46, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay {
                        Group {
                            if let latestFrame {
                                Image(decorative: latestFrame, scale: 1.0, orientation: .up)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFill()
                                    .clipped()
                            } else {
                                PlaceholderHomeScreenView()
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 46, style: .continuous))
                    }
                    .padding(10)
                    .overlay(alignment: .top) {
                        DynamicIslandView()
                            .offset(y: 17)
                    }
                    .overlay(alignment: .bottom) {
                        if latestFrame == nil, let placeholderCaption {
                            placeholderBanner(text: placeholderCaption)
                                .padding(.bottom, 18)
                        }
                    }
            }
            .contentShape(RoundedRectangle(cornerRadius: 56, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if dragStart == nil {
                            dragStart = value.startLocation
                            didDrag = false
                        }

                        guard let start = dragStart else { return }

                        let movement = hypot(value.location.x - start.x, value.location.y - start.y)
                        if movement > 2 {
                            if !didDrag {
                                didDrag = true
                                onDragStart(start, frame)
                            }
                            onDragUpdate(start, value.location, frame)
                        }
                    }
                    .onEnded { value in
                        defer {
                            dragStart = nil
                            didDrag = false
                        }

                        if didDrag {
                            if let start = dragStart {
                                onDragEnd(start, value.location, frame)
                            }
                            return
                        }

                        onTap(value.location, frame)
                    }
            )
        }
        .aspectRatio(393.0 / 852.0, contentMode: .fit)
        .frame(maxHeight: 660)
    }

    private func placeholderBanner(text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(.white)

            Text(text)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.55))
        )
        .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 4)
    }
}

private struct DynamicIslandView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color.black)
            .frame(width: 126, height: 34)
            .overlay(alignment: .leading) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 8, height: 8)
                    Circle()
                        .fill(Color.white.opacity(0.10))
                        .frame(width: 8, height: 8)
                }
                .padding(.leading, 18)
            }
            .shadow(color: .black.opacity(0.25), radius: 10, x: 0, y: 4)
    }
}
