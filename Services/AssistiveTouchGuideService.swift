import Combine
import Foundation

@MainActor
protocol AssistiveTouchGuideServicing: ObservableObject {
    var status: ConnectionStatus { get }
    var phaseDescription: String { get }
    var setupSteps: [String] { get }
    func openGuide()
    func markSetupComplete()
    func noteBluetoothHIDReady()
    func markPointerDeviceConnected()
}

@MainActor
final class AssistiveTouchGuideService: AssistiveTouchGuideServicing {
    @Published private(set) var status: ConnectionStatus = .waiting
    @Published private(set) var phaseDescription = "AssistiveTouch must be On on iPhone"

    let setupSteps = [
        "Settings → Accessibility → Touch → AssistiveTouch → On.",
        "AssistiveTouch → Geräte → Bluetooth-Geräte → P2Screen auswählen.",
        "A grey circular pointer must appear on the iPhone screen.",
        "Return to Phone2Screen and tap the mirrored frame."
    ]

    private let defaultsKey = "assistiveTouchPointerReady"

    init() {
        if UserDefaults.standard.bool(forKey: defaultsKey) {
            status = .connected
            phaseDescription = "Pointer active — tap mirror frame to control iPhone"
        }
    }

    func openGuide() {
        print("AssistiveTouch setup:")
        for (index, step) in setupSteps.enumerated() {
            print("  \(index + 1). \(step)")
        }
    }

    func markSetupComplete() {
        markPointerDeviceConnected()
    }

    func noteBluetoothHIDReady() {
        guard status != .connected else { return }
        status = .connecting
        phaseDescription = "On iPhone: AssistiveTouch → Geräte → Bluetooth-Geräte → P2Screen. Wait for grey pointer."
    }

    func markPointerDeviceConnected() {
        UserDefaults.standard.set(true, forKey: defaultsKey)
        status = .connected
        phaseDescription = "Pointer active — tap mirror frame to control iPhone"
    }
}