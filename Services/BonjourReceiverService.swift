// FUTURE / EXPERIMENTAL
// Not part of the macOS MVP build.

import Combine
import Foundation
import Network

@MainActor
protocol BonjourReceiverServicing: ObservableObject {
    var isAdvertising: Bool { get }
    func startAdvertising() throws
    func advertise(on listener: NWListener, serviceName: String)
    func stopAdvertising()
}

@MainActor
final class BonjourReceiverService: NSObject, BonjourReceiverServicing {
    @Published private(set) var isAdvertising = false

    private var browser: NWBrowser?
    private let browserQueue = DispatchQueue(label: "ai.auxera.phone2screen.bonjour.browser")

    func startAdvertising() throws {
        // Legacy compatibility hook. The real listener-based advertising is driven
        // by `advertise(on:serviceName:)` so the published service always matches
        // the active TCP receiver.
        print("Bonjour placeholder: startAdvertising() is handled by the TCP listener")
    }

    func advertise(on listener: NWListener, serviceName: String) {
        let txt: [String: Data] = [
            "app": Data("Phone2Screen".utf8),
            "version": Data("0.1".utf8),
            "deviceName": Data(serviceName.utf8)
        ]

        listener.service = NWListener.Service(
            name: serviceName,
            type: "_phone2screen._tcp",
            domain: "local.",
            txtRecord: NetService.data(fromTXTRecord: txt)
        )

        let browser = NWBrowser(for: .bonjour(type: "_phone2screen._tcp", domain: "local."), using: .tcp)
        browser.stateUpdateHandler = { state in
            print("Bonjour browser state: \(state)")
        }
        browser.browseResultsChangedHandler = { results, _ in
            print("Bonjour browser results: \(results.count)")
        }
        browser.start(queue: browserQueue)
        self.browser = browser

        isAdvertising = true
        print("Bonjour advertised via listener: _phone2screen._tcp on \(serviceName)")
    }

    func stopAdvertising() {
        browser?.cancel()
        browser = nil
        isAdvertising = false
        print("Bonjour advertisement stopped")
    }
}
