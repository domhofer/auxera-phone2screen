import CoreGraphics
import Foundation

enum MirrorScreenCrop {
    /// Minimal AirPlay letterboxing trim (~6 px top, ~6 px bottom at 498×1080).
    static let topFraction: CGFloat = 0.006
    static let bottomFraction: CGFloat = 0.006
    static let cornerRadiusFraction: CGFloat = 0.112

    static let referenceFrameSize = CGSize(width: 498, height: 1080)

    static var contentAspectRatio: CGFloat {
        let croppedHeight = referenceFrameSize.height * (1 - topFraction - bottomFraction)
        guard croppedHeight > 0 else { return 393.0 / 852.0 }
        return referenceFrameSize.width / croppedHeight
    }

    static func cornerRadius(forWidth width: CGFloat) -> CGFloat {
        width * cornerRadiusFraction
    }

    static func apply(to image: CGImage) -> CGImage {
        let width = image.width
        let height = image.height
        let top = Int((CGFloat(height) * topFraction).rounded())
        let bottom = Int((CGFloat(height) * bottomFraction).rounded())
        let cropHeight = height - top - bottom

        guard width > 0, cropHeight > 0 else { return image }

        let rect = CGRect(x: 0, y: top, width: width, height: cropHeight)
        return image.cropping(to: rect) ?? image
    }
}