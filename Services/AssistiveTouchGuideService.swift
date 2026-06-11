import Combine
import Foundation

@MainActor
protocol AssistiveTouchGuideServicing: ObservableObject {
    var status: ConnectionStatus { get }
    func openGuide()
    func markSetupComplete()
}

@MainActor
final class AssistiveTouchGuideService: AssistiveTouchGuideServicing {
    @Published private(set) var status: ConnectionStatus = .waiting

    func openGuide() {
        // TODO: Replace with a richer guide and state detection.
        print("TODO: Open AssistiveTouch guide. Path: Settings → Accessibility → Touch → AssistiveTouch → On")
    }

    func markSetupComplete() {
        // TODO: Detect AssistiveTouch state from the actual device.
        status = .connected
    }
}
