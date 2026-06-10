import Foundation

@MainActor
protocol BluetoothHIDServicing: AnyObject {
    var status: ConnectionStatus { get }
    func startAdvertising() async throws
    func stopAdvertising()
}

@MainActor
final class BluetoothHIDService: BluetoothHIDServicing {
    private(set) var status: ConnectionStatus = .waiting

    func startAdvertising() async throws {
        // TODO: Replace with the real Bluetooth HID advertising pipeline.
        status = .connecting
        print("TODO: Bluetooth HID advertising is not implemented yet.")
    }

    func stopAdvertising() {
        // TODO: Tear down the real Bluetooth session here.
        status = .idle
        print("TODO: Bluetooth HID stop is not implemented yet.")
    }
}
