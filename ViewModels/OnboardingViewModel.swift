import Combine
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
    @Published private(set) var bluetoothStatusText = "Tap Prepare Bluetooth to start advertising."

    let localDevice: DeviceInfo
    private let bluetoothService: any BluetoothHIDServicing
    private let assistiveTouchGuideService: any AssistiveTouchGuideServicing
    private var cancellables = Set<AnyCancellable>()

    init(
        localDevice: DeviceInfo = DeviceInfo(),
        bluetoothService: any BluetoothHIDServicing = BluetoothHIDService(),
        assistiveTouchGuideService: any AssistiveTouchGuideServicing = AssistiveTouchGuideService()
    ) {
        self.localDevice = localDevice
        self.bluetoothService = bluetoothService
        self.assistiveTouchGuideService = assistiveTouchGuideService
        bindBluetoothService()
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

    func markAssistiveTouchComplete() {
        assistiveTouchGuideService.markSetupComplete()
    }

    func reset() {
        currentStep = .welcome
        isCompleted = false
        bluetoothPairingPhase = .waitingForIPhone
        bluetoothStatusText = "Tap Prepare Bluetooth to start advertising."
    }

    private func bindBluetoothService() {
        guard let bluetooth = bluetoothService as? BluetoothHIDService else { return }

        bluetooth.$phaseDescription
            .receive(on: RunLoop.main)
            .sink { [weak self] text in
                self?.bluetoothStatusText = text
            }
            .store(in: &cancellables)

        bluetooth.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                self?.syncPairingPhase(from: status)
            }
            .store(in: &cancellables)
    }

    private func syncPairingPhase(from status: ConnectionStatus) {
        switch status {
        case .connecting, .waiting:
            if bluetoothPairingPhase == .waitingForIPhone {
                bluetoothPairingPhase = .pairing
            }
        case .connected:
            bluetoothPairingPhase = .ready
        case .unavailable, .failed:
            if bluetoothPairingPhase != .waitingForIPhone {
                bluetoothPairingPhase = .pairing
            }
        case .idle:
            break
        }
    }
}
