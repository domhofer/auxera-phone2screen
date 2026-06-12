import AppKit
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
        let url = URL(string: "https://github.com/auxera-ai/auxera-phone2screen/blob/main/docs/receiver-research.md")!
        NSWorkspace.shared.open(url)
    }
}
