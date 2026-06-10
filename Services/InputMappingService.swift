import AppKit
import CoreGraphics
import Foundation

@MainActor
protocol InputMappingServicing: AnyObject {
    func normalizedPoint(in size: CGSize, location: CGPoint) -> CGPoint
    func logTap(at location: CGPoint, in size: CGSize)
    func logDrag(start: CGPoint, current: CGPoint, in size: CGSize)
    func keyDescription(for event: NSEvent) -> String
    func logKeyPress(_ key: String)
}

@MainActor
final class InputMappingService: InputMappingServicing {
    func normalizedPoint(in size: CGSize, location: CGPoint) -> CGPoint {
        guard size.width > 0, size.height > 0 else {
            return .zero
        }

        let x = min(max(location.x / size.width, 0), 1)
        let y = min(max(location.y / size.height, 0), 1)
        return CGPoint(x: x, y: y)
    }

    func logTap(at location: CGPoint, in size: CGSize) {
        let normalized = normalizedPoint(in: size, location: location)
        print(
            String(
                format: "Tap normalized: x=%.3f, y=%.3f",
                normalized.x,
                normalized.y
            )
        )
    }

    func logDrag(start: CGPoint, current: CGPoint, in size: CGSize) {
        let normalizedStart = normalizedPoint(in: size, location: start)
        let normalizedCurrent = normalizedPoint(in: size, location: current)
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
