import Foundation

@MainActor
protocol AssistiveTouchGuideServicing: AnyObject {
    var status: ConnectionStatus { get }
    func openGuide()
    func markSetupComplete()
}

@MainActor
final class AssistiveTouchGuideService: AssistiveTouchGuideServicing {
    private(set) var status: ConnectionStatus = .waiting

    func openGuide() {
        // TODO: Replace with a richer guide and state detection.
        print("TODO: AssistiveTouch guide is not implemented yet.")
    }

    func markSetupComplete() {
        // TODO: Detect AssistiveTouch state from the actual device.
        status = .connected
    }
}
