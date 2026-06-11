import Foundation

enum BluetoothPairingPhase: Int, CaseIterable, Identifiable {
    case waitingForIPhone
    case pairing
    case paired
    case restartRequired
    case ready

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .waitingForIPhone:
            return "Waiting for iPhone"
        case .pairing:
            return "Pairing"
        case .paired:
            return "Paired"
        case .restartRequired:
            return "Restart Required"
        case .ready:
            return "Ready"
        }
    }
}

@MainActor
final class OnboardingViewModel: ObservableObject {
    @Published var currentStep: SetupStep = .welcome
    @Published var isCompleted = false
    @Published private(set) var bluetoothPairingPhase: BluetoothPairingPhase = .waitingForIPhone

    let localDevice: DeviceInfo
    private let bluetoothService: any BluetoothHIDServicing

    init(
        localDevice: DeviceInfo = DeviceInfo(),
        bluetoothService: any BluetoothHIDServicing = BluetoothHIDService()
    ) {
        self.localDevice = localDevice
        self.bluetoothService = bluetoothService
    }

    var canGoBack: Bool {
        currentStep.previous != nil
    }

    var continueButtonTitle: String {
        currentStep == .welcome ? "Get Started" : "Continue"
    }

    var stepIndex: Int {
        SetupStep.allCases.firstIndex(of: currentStep) ?? 0
    }

    var stepCount: Int {
        SetupStep.allCases.count
    }

    var airPlayTargetName: String {
        "Phone2Screen — \(localDevice.localizedName)"
    }

    func goBack() {
        guard let previous = currentStep.previous else { return }
        currentStep = previous
    }

    func goForward() {
        if let next = currentStep.next {
            currentStep = next
        } else {
            // TODO: Hook this transition to the real setup state machine.
            isCompleted = true
        }
    }

    func prepareBluetoothTapped() {
        bluetoothPairingPhase = .pairing

        Task { @MainActor in
            await bluetoothService.prepareBluetooth()
        }
    }

    func markBluetoothPaired() {
        bluetoothPairingPhase = .paired
    }

    func markBluetoothReady() {
        bluetoothPairingPhase = .ready
    }

    func reset() {
        currentStep = .welcome
        isCompleted = false
        bluetoothPairingPhase = .waitingForIPhone
    }
}
