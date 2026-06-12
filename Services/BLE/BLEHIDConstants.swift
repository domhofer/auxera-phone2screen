import CoreBluetooth
import Foundation

enum BLEHIDConstants {
    /// Short 16-bit SIG UUIDs (e.g. "1812") are rejected by CoreBluetooth for HID.
    /// The full Bluetooth base UUID form is required on macOS.
    private static func sigUUID(_ short: String) -> CBUUID {
        let normalized = short.uppercased().padding(toLength: 4, withPad: "0", startingAt: 0)
        return CBUUID(string: "0000\(normalized)-0000-1000-8000-00805F9B34FB")
    }

    nonisolated(unsafe) static let serviceUUID = sigUUID("1812")
    nonisolated(unsafe) static let hidInformationUUID = sigUUID("2A4A")
    nonisolated(unsafe) static let reportMapUUID = sigUUID("2A4B")
    nonisolated(unsafe) static let hidControlPointUUID = sigUUID("2A4C")
    nonisolated(unsafe) static let reportUUID = sigUUID("2A4D")
    nonisolated(unsafe) static let bootMouseInputReportUUID = sigUUID("2A33")
    nonisolated(unsafe) static let protocolModeUUID = sigUUID("2A4E")
    nonisolated(unsafe) static let reportReferenceDescriptorUUID = sigUUID("2908")

    nonisolated(unsafe) static let batteryServiceUUID = sigUUID("180F")
    nonisolated(unsafe) static let batteryLevelUUID = sigUUID("2A19")
    nonisolated(unsafe) static let deviceInfoServiceUUID = sigUUID("180A")
    nonisolated(unsafe) static let manufacturerNameUUID = sigUUID("2A29")
    nonisolated(unsafe) static let pnpIDUUID = sigUUID("2A50")

    /// HID Mouse appearance (Bluetooth Assigned Numbers 0x03C2).
    static let mouseAppearance: UInt16 = 0x03C2

    /// Short BLE name — must fit in the 31-byte advertisement packet alongside the HID UUID.
    static let localName = "P2Screen"
    /// Longer name shown in Phone2Screen UI copy.
    static let displayName = "Phone2Screen"
}