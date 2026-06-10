import Foundation

@MainActor
final class OnboardingViewModel: ObservableObject {
    @Published var currentStep: SetupStep = .welcome
    @Published var isCompleted = false

    let localDevice: DeviceInfo

    init(localDevice: DeviceInfo = DeviceInfo()) {
        self.localDevice = localDevice
    }

    var canGoBack: Bool {
        currentStep.previous != nil
    }

    var continueButtonTitle: String {
        "Continue"
    }

    var stepIndex: Int {
        SetupStep.allCases.firstIndex(of: currentStep) ?? 0
    }

    var stepCount: Int {
        SetupStep.allCases.count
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

    func reset() {
        currentStep = .welcome
        isCompleted = false
    }
}
