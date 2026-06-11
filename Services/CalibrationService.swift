// FUTURE / EXPERIMENTAL
// Not part of the macOS MVP build.

import Combine
import Foundation

struct CalibrationTransform: Hashable {
    let scaleX: Double
    let scaleY: Double
    let offsetX: Double
    let offsetY: Double
}

@MainActor
protocol CalibrationServicing: ObservableObject {
    var measurements: [PointerCalibrationMeasurement] { get }
    var transform: CalibrationTransform? { get }
    func store(_ measurement: PointerCalibrationMeasurement)
    func reset()
}

@MainActor
final class CalibrationService: CalibrationServicing {
    @Published private(set) var measurements: [PointerCalibrationMeasurement] = []
    @Published private(set) var transform: CalibrationTransform?

    func store(_ measurement: PointerCalibrationMeasurement) {
        measurements.append(measurement)
        transform = computeTransform()
        print("Calibration received: \(measurement.kind) #\(measurement.sequence)")
    }

    func reset() {
        measurements.removeAll()
        transform = nil
    }

    private func computeTransform() -> CalibrationTransform? {
        guard !measurements.isEmpty else { return nil }

        let validX = measurements.filter { $0.expectedX != 0 }
        let validY = measurements.filter { $0.expectedY != 0 }

        let scaleX = validX.isEmpty ? 1.0 : validX.map { $0.actualX / $0.expectedX }.reduce(0, +) / Double(validX.count)
        let scaleY = validY.isEmpty ? 1.0 : validY.map { $0.actualY / $0.expectedY }.reduce(0, +) / Double(validY.count)
        let offsetX = measurements.map { $0.actualX - $0.expectedX }.reduce(0, +) / Double(measurements.count)
        let offsetY = measurements.map { $0.actualY - $0.expectedY }.reduce(0, +) / Double(measurements.count)

        return CalibrationTransform(scaleX: scaleX, scaleY: scaleY, offsetX: offsetX, offsetY: offsetY)
    }
}
