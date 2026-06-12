import AppKit
import Combine
import CoreGraphics
import Foundation

@MainActor
protocol BluetoothHIDServicing: ObservableObject {
    var status: ConnectionStatus { get }
    var phaseDescription: String { get }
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
    @Published private(set) var phaseDescription = "Bluetooth HID idle"

    private let peripheral = BLEHIDPeripheral()
    private var pointerDriver = BLEPointerDriver()

    init() {
        peripheral.onPhaseChange = { [weak self] phase in
            Task { @MainActor [weak self] in
                self?.applyPhase(phase)
            }
        }
        peripheral.onStatusMessageChange = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.applyStatusMessage(message)
            }
        }
    }

    func prepareBluetooth() async {
        status = .connecting
        phaseDescription = "Starting BLE HID peripheral…"
        peripheral.startAdvertising()
    }

    func openBluetoothSelector() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Bluetooth-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        status = .connecting
        phaseDescription = "Pair iPhone: Settings → Bluetooth → Phone2Screen"
    }

    func markRestartRequired() {
        status = .unavailable
        phaseDescription = "Bluetooth restart required on iPhone"
    }

    func connectAfterRestart() {
        status = .connected
        phaseDescription = "iPhone paired (manual confirmation)"
    }

    func updateSurfaceSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        pointerDriver.surfaceSize = size
    }

    func sendMouseDelta(deltaX: CGFloat, deltaY: CGFloat, in frame: CGRect) {
        guard status == .connected else { return }
        guard frame.width > 0, frame.height > 0 else { return }

        let scaleX = pointerDriver.surfaceSize.width / frame.width
        let scaleY = pointerDriver.surfaceSize.height / frame.height
        var remainingX = Int((deltaX * scaleX).rounded())
        var remainingY = Int((-deltaY * scaleY).rounded())

        var steps: [(UInt8, Int8, Int8)] = []
        while remainingX != 0 || remainingY != 0 {
            let stepX = Int8(clamping: remainingX)
            let stepY = Int8(clamping: remainingY)
            steps.append((0, stepX, stepY))
            remainingX -= Int(stepX)
            remainingY -= Int(stepY)
            if stepX == 0 && stepY == 0 { break }
        }
        guard !steps.isEmpty else { return }
        peripheral.sendMouseReportSequence(steps)
    }

    func sendMouseMove(location: CGPoint) {
        guard status == .connected else { return }
        let steps = pointerDriver.movementSteps(to: location)
        guard !steps.isEmpty else { return }
        peripheral.sendMouseReportSequence(steps)
    }

    func sendMouseClick(location: CGPoint) {
        guard status == .connected else {
            print("BLE HID click ignored (not connected): x=\(location.x), y=\(location.y)")
            return
        }
        let steps = pointerDriver.clickSteps(at: location)
        print(String(format: "BLE HID: tap at x=%.3f y=%.3f (%d reports)", location.x, location.y, steps.count))
        peripheral.sendMouseReportSequence(steps, pauseBeforeLast: 2)
    }

    func sendKey(_ key: String) {
        guard status == .connected else { return }
        // Keyboard HID report map is a follow-up; iPhone already accepts BT keyboards when paired.
        print("BLE HID key (keyboard report TODO): \(key)")
    }

    func stop() {
        peripheral.stop()
        pointerDriver.resetCursor()
        status = .idle
        phaseDescription = "Bluetooth HID stopped"
    }

    private func applyPhase(_ phase: BLEHIDConnectionPhase) {
        switch phase {
        case .bluetoothUnavailable:
            status = .unavailable
            phaseDescription = peripheral.statusMessage
        case .idle:
            status = .idle
            if peripheral.statusMessage.hasPrefix("Waiting") || peripheral.statusMessage.hasPrefix("Bluetooth is resetting") {
                phaseDescription = peripheral.statusMessage
            } else {
                phaseDescription = "BLE HID idle"
            }
        case .advertising:
            status = .waiting
            phaseDescription = peripheral.statusMessage
        case .connected:
            status = .connected
            phaseDescription = "iPhone subscribed to HID reports"
            pointerDriver.resetCursor()
        }
    }

    private func applyStatusMessage(_ message: String) {
        switch status {
        case .unavailable, .waiting, .connecting, .idle:
            phaseDescription = message
        case .connected, .failed:
            break
        }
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