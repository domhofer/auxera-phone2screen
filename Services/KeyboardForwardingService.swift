import AppKit
import Combine
import Foundation

@MainActor
protocol KeyboardForwardingServicing: ObservableObject {
    var lastKeyDescription: String? { get }
    func forward(event: NSEvent)
    func forward(keyDescription: String)
}

@MainActor
final class KeyboardForwardingService: KeyboardForwardingServicing {
    @Published private(set) var lastKeyDescription: String?

    func forward(event: NSEvent) {
        let description = event.charactersIgnoringModifiers?.isEmpty == false
            ? event.charactersIgnoringModifiers ?? "unknown"
            : "keyCode:\(event.keyCode)"
        forward(keyDescription: description)
    }

    func forward(keyDescription: String) {
        lastKeyDescription = keyDescription
        print("Keyboard forwarded: \(keyDescription)")
    }
}
