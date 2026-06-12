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
    let onMouseDelta: (CGFloat, CGFloat, CGRect) -> Void

    @State private var dragStart: CGPoint?
    @State private var didDrag = false

    private let bezelWidth: CGFloat = 4

    init(
        latestFrame: CGImage? = nil,
        placeholderCaption: String? = nil,
        onTap: @escaping (CGPoint, CGRect) -> Void = { _, _ in },
        onDragStart: @escaping (CGPoint, CGRect) -> Void = { _, _ in },
        onDragUpdate: @escaping (CGPoint, CGPoint, CGRect) -> Void = { _, _, _ in },
        onDragEnd: @escaping (CGPoint, CGPoint, CGRect) -> Void = { _, _, _ in },
        onMouseDelta: @escaping (CGFloat, CGFloat, CGRect) -> Void = { _, _, _ in }
    ) {
        self.latestFrame = latestFrame
        self.placeholderCaption = placeholderCaption
        self.onTap = onTap
        self.onDragStart = onDragStart
        self.onDragUpdate = onDragUpdate
        self.onDragEnd = onDragEnd
        self.onMouseDelta = onMouseDelta
    }

    var body: some View {
        GeometryReader { geometry in
            let outerSize = geometry.size
            let screenRect = CGRect(
                x: bezelWidth,
                y: bezelWidth,
                width: max(outerSize.width - bezelWidth * 2, 0),
                height: max(outerSize.height - bezelWidth * 2, 0)
            )
            let cornerRadius = MirrorScreenCrop.cornerRadius(forWidth: screenRect.width)

            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius + bezelWidth, style: .continuous)
                    .fill(Color.black)
                    .shadow(color: .black.opacity(0.22), radius: 24, x: 0, y: 18)

                screenContent(in: screenRect, cornerRadius: cornerRadius)
                    .overlay {
                        MirrorMouseCaptureView { deltaX, deltaY in
                            onMouseDelta(deltaX, deltaY, screenRect)
                        }
                        .frame(width: screenRect.width, height: screenRect.height)
                        .position(x: screenRect.midX, y: screenRect.midY)
                    }
                    .overlay(alignment: .bottom) {
                        if latestFrame == nil, let placeholderCaption {
                            placeholderBanner(text: placeholderCaption)
                                .padding(.bottom, 18)
                        }
                    }
            }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius + bezelWidth, style: .continuous))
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
                                onDragStart(start, screenRect)
                            }
                            onDragUpdate(start, value.location, screenRect)
                        }
                    }
                    .onEnded { value in
                        defer {
                            dragStart = nil
                            didDrag = false
                        }

                        if didDrag {
                            if let start = dragStart {
                                onDragEnd(start, value.location, screenRect)
                            }
                            return
                        }

                        onTap(value.location, screenRect)
                    }
            )
        }
        .aspectRatio(MirrorScreenCrop.contentAspectRatio, contentMode: .fit)
        .frame(maxHeight: 660)
    }

    @ViewBuilder
    private func screenContent(in screenRect: CGRect, cornerRadius: CGFloat) -> some View {
        Group {
            if let latestFrame {
                Image(decorative: MirrorScreenCrop.apply(to: latestFrame), scale: 1.0, orientation: .up)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFill()
            } else {
                PlaceholderHomeScreenView()
            }
        }
        .frame(width: screenRect.width, height: screenRect.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .position(x: screenRect.midX, y: screenRect.midY)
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