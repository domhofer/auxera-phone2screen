import AppKit
import Combine
import Foundation

@MainActor
protocol BluetoothHIDServicing: ObservableObject {
    var status: ConnectionStatus { get }
    func prepareBluetooth() async
    func openBluetoothSelector()
    func markRestartRequired()
    func connectAfterRestart()
    func sendMouseMove(location: CGPoint)
    func sendMouseClick(location: CGPoint)
    func sendKey(_ key: String)
    func stop()
}

@MainActor
final class BluetoothHIDService: BluetoothHIDServicing {
    @Published private(set) var status: ConnectionStatus = .idle

    func prepareBluetooth() async {
        status = .waiting
        print("Bluetooth placeholder action called: prepareBluetooth()")
    }

    func openBluetoothSelector() {
        status = .connecting
        print("Bluetooth placeholder action called: openBluetoothSelector()")
    }

    func markRestartRequired() {
        status = .unavailable
        print("Bluetooth placeholder action called: markRestartRequired()")
    }

    func connectAfterRestart() {
        status = .connected
        print("Bluetooth placeholder action called: connectAfterRestart()")
    }

    func sendMouseMove(location: CGPoint) {
        print(String(format: "Bluetooth placeholder action called: sendMouseMove(x=%.3f, y=%.3f)", location.x, location.y))
    }

    func sendMouseClick(location: CGPoint) {
        print(String(format: "Bluetooth placeholder action called: sendMouseClick(x=%.3f, y=%.3f)", location.x, location.y))
    }

    func sendKey(_ key: String) {
        print("Bluetooth placeholder action called: sendKey(\(key))")
    }

    func stop() {
        status = .idle
        print("Bluetooth placeholder action called: stop()")
    }
}
