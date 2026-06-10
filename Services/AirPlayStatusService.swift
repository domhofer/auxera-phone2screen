import Foundation

@MainActor
protocol AirPlayStatusServicing: AnyObject {
    var status: ConnectionStatus { get }
    func refreshStatus() async
    func connect() async throws
    func disconnect()
}

@MainActor
final class AirPlayStatusService: AirPlayStatusServicing {
    private(set) var status: ConnectionStatus = .waiting

    func refreshStatus() async {
        // TODO: Detect the actual AirPlay mirroring state here.
        print("TODO: AirPlay status refresh is not implemented yet.")
    }

    func connect() async throws {
        // TODO: Connect to the real AirPlay mirroring session here.
        status = .connecting
        print("TODO: AirPlay connect is not implemented yet.")
    }

    func disconnect() {
        // TODO: Disconnect the real AirPlay session here.
        status = .idle
        print("TODO: AirPlay disconnect is not implemented yet.")
    }
}
