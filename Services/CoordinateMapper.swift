import CoreGraphics
import Foundation

struct CoordinateMapper {
    func normalize(point: CGPoint, in frame: CGRect) -> CGPoint {
        guard frame.width > 0, frame.height > 0 else { return .zero }

        return CGPoint(
            x: clamp((point.x - frame.minX) / frame.width),
            y: clamp((point.y - frame.minY) / frame.height)
        )
    }

    func denormalize(point: CGPoint, surface: CGSize) -> CGPoint {
        guard surface.width > 0, surface.height > 0 else { return .zero }

        return CGPoint(
            x: clamp(point.x) * surface.width,
            y: clamp(point.y) * surface.height
        )
    }

    private func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }
}
