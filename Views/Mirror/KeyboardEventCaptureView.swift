import AppKit
import SwiftUI

struct KeyboardEventCaptureView: NSViewRepresentable {
    let onKeyDown: (NSEvent) -> Void
    let onScrollWheel: (NSEvent) -> Void

    func makeNSView(context: Context) -> EventCaptureNSView {
        let view = EventCaptureNSView()
        view.onKeyDown = onKeyDown
        view.onScrollWheel = onScrollWheel
        return view
    }

    func updateNSView(_ nsView: EventCaptureNSView, context: Context) {
        nsView.onKeyDown = onKeyDown
        nsView.onScrollWheel = onScrollWheel
    }
}

final class EventCaptureNSView: NSView {
    var onKeyDown: ((NSEvent) -> Void)?
    var onScrollWheel: ((NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func keyDown(with event: NSEvent) {
        onKeyDown?(event)
    }

    override func scrollWheel(with event: NSEvent) {
        onScrollWheel?(event)
    }
}
