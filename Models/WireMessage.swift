// FUTURE / EXPERIMENTAL
// Not part of the macOS MVP build.

import Foundation

enum WireMessageKind: String, Codable {
    case hello
    case frame
    case calibration
    case keyboardCommand
}

struct WireMessage: Codable, Hashable {
    let kind: WireMessageKind
    let payload: String?
    let timestamp: Double?
}
