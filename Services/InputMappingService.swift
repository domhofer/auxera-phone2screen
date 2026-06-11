import AppKit
import CoreGraphics
import Foundation

@MainActor
protocol InputMappingServicing {
    func normalizedPoint(point: CGPoint, in frame: CGRect) -> CGPoint
    func logTap(at location: CGPoint, in frame: CGRect)
    func logDrag(start: CGPoint, current: CGPoint, in frame: CGRect)
    func logScroll(deltaX: CGFloat, deltaY: CGFloat)
    func keyDescription(for event: NSEvent) -> String
    func logKeyPress(_ key: String)
}

@MainActor
final class InputMappingService: InputMappingServicing {
    private let mapper = CoordinateMapper()

    func normalizedPoint(point: CGPoint, in frame: CGRect) -> CGPoint {
        mapper.normalize(point: point, in: frame)
    }

    func logTap(at location: CGPoint, in frame: CGRect) {
        let normalized = normalizedPoint(point: location, in: frame)
        print(String(format: "Tap normalized: x=%.3f, y=%.3f", normalized.x, normalized.y))
    }

    func logDrag(start: CGPoint, current: CGPoint, in frame: CGRect) {
        let normalizedStart = normalizedPoint(point: start, in: frame)
        let normalizedCurrent = normalizedPoint(point: current, in: frame)
        print(
            String(
                format: "Drag normalized: start=(x=%.3f, y=%.3f), current=(x=%.3f, y=%.3f)",
                normalizedStart.x,
                normalizedStart.y,
                normalizedCurrent.x,
                normalizedCurrent.y
            )
        )
    }

    func logScroll(deltaX: CGFloat, deltaY: CGFloat) {
        print(String(format: "Scroll: deltaX=%.3f, deltaY=%.3f", deltaX, deltaY))
    }

    func keyDescription(for event: NSEvent) -> String {
        if let characters = event.charactersIgnoringModifiers, !characters.isEmpty {
            return characters
        }

        return "keyCode:\(event.keyCode)"
    }

    func logKeyPress(_ key: String) {
        print("Key pressed: \(key)")
    }
}
