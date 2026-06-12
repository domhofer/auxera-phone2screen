import AppKit
import SwiftUI

struct MirrorMouseCaptureView: NSViewRepresentable {
    let onMouseDelta: (CGFloat, CGFloat) -> Void

    func makeNSView(context: Context) -> MirrorMouseCaptureNSView {
        let view = MirrorMouseCaptureNSView()
        view.onMouseDelta = onMouseDelta
        return view
    }

    func updateNSView(_ nsView: MirrorMouseCaptureNSView, context: Context) {
        nsView.onMouseDelta = onMouseDelta
    }
}

final class MirrorMouseCaptureNSView: NSView {
    var onMouseDelta: ((CGFloat, CGFloat) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func mouseMoved(with event: NSEvent) {
        forwardDelta(from: event)
    }

    override func mouseDragged(with event: NSEvent) {
        forwardDelta(from: event)
    }

    private func forwardDelta(from event: NSEvent) {
        let deltaX = event.deltaX
        let deltaY = event.deltaY
        guard deltaX != 0 || deltaY != 0 else { return }
        onMouseDelta?(deltaX, deltaY)
    }
}