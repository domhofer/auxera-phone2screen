import CoreBluetooth
import Foundation

enum BLEHIDAuxiliaryServices {
    static func makeBatteryService() -> CBMutableService {
        // Cached values on macOS CBPeripheralManager must use read-only properties (no notify).
        let level = CBMutableCharacteristic(
            type: BLEHIDConstants.batteryLevelUUID,
            properties: [.read],
            value: Data([100]),
            permissions: [.readable, .readEncryptionRequired]
        )

        let service = CBMutableService(type: BLEHIDConstants.batteryServiceUUID, primary: true)
        service.characteristics = [level]
        return service
    }

    static func makeDeviceInformationService() -> CBMutableService {
        let manufacturer = CBMutableCharacteristic(
            type: BLEHIDConstants.manufacturerNameUUID,
            properties: [.read],
            value: Data("Auxera".utf8),
            permissions: [.readable, .readEncryptionRequired]
        )

        // PnP ID: USB vendor Apple 0x05AC, product 0x0001 (common pattern for BLE HID mice).
        let pnpID = CBMutableCharacteristic(
            type: BLEHIDConstants.pnpIDUUID,
            properties: [.read],
            value: Data([0x02, 0xAC, 0x05, 0x00, 0x00, 0x01, 0x00]),
            permissions: [.readable, .readEncryptionRequired]
        )

        let service = CBMutableService(type: BLEHIDConstants.deviceInfoServiceUUID, primary: true)
        service.characteristics = [manufacturer, pnpID]
        return service
    }
}