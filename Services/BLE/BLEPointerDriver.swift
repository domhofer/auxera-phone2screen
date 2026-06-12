import CoreGraphics
import Foundation

/// Maps mirror-frame coordinates to BLE HID relative mouse reports for AssistiveTouch.
struct BLEPointerDriver {
    /// iPhone logical surface used for AssistiveTouch pointer mapping.
    var surfaceSize: CGSize = CGSize(width: 393, height: 852)

    private(set) var cursorNormalized = CGPoint(x: 0.5, y: 0.5)
    private let mapper = CoordinateMapper()

    mutating func movementSteps(to targetNormalized: CGPoint) -> [(UInt8, Int8, Int8)] {
        let target = clamp(targetNormalized)
        let currentPixels = mapper.denormalize(point: cursorNormalized, surface: surfaceSize)
        let targetPixels = mapper.denormalize(point: target, surface: surfaceSize)

        var remainingX = Int((targetPixels.x - currentPixels.x).rounded())
        var remainingY = Int((targetPixels.y - currentPixels.y).rounded())
        var steps: [(UInt8, Int8, Int8)] = []

        while remainingX != 0 || remainingY != 0 {
            let stepX = Int8(clamping: remainingX)
            let stepY = Int8(clamping: remainingY)
            steps.append((0, stepX, stepY))
            remainingX -= Int(stepX)
            remainingY -= Int(stepY)
            if stepX == 0 && stepY == 0 { break }
        }

        cursorNormalized = target
        return steps
    }

    mutating func clickSteps(at normalized: CGPoint) -> [(UInt8, Int8, Int8)] {
        var steps = movementSteps(to: normalized)
        steps.append((0x01, 0, 0))
        steps.append((0x00, 0, 0))
        return steps
    }

    mutating func resetCursor(to normalized: CGPoint = CGPoint(x: 0.5, y: 0.5)) {
        cursorNormalized = clamp(normalized)
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
    }
}

private extension Int8 {
    init(clamping value: Int) {
        if value > 127 {
            self = 127
        } else if value < -127 {
            self = -127
        } else {
            self = Int8(value)
        }
    }
}