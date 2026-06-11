// FUTURE / EXPERIMENTAL
// Not part of the macOS MVP build.

import Foundation

struct PointerCalibrationMeasurement: Codable, Identifiable, Hashable {
    let id = UUID()
    let type: String
    let sequence: Int
    let kind: String
    let targetID: String
    let coordinateOrigin: String
    let index: Int
    let expectedX: Double
    let expectedY: Double
    let actualX: Double
    let actualY: Double
    let width: Double
    let height: Double
    let timestamp: Double
}
