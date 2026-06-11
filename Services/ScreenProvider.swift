import Foundation

@MainActor
protocol ScreenProvider: AnyObject {
    var status: ConnectionStatus { get }
    func openAirPlayInstructions()
}

@MainActor
final class AirPlayInstructionService: ScreenProvider {
    private(set) var status: ConnectionStatus = .waiting

    func openAirPlayInstructions() {
        // TODO: Replace this placeholder with a richer help surface or native instructions panel.
        print("TODO: Open native Screen Mirroring instructions.")
    }
}
