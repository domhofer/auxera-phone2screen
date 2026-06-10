import AppKit
import Foundation

@MainActor
final class MirrorViewModel: ObservableObject {
    @Published private(set) var bluetoothStatus: ConnectionStatus = .waiting
    @Published private(set) var assistiveTouchStatus: ConnectionStatus = .waiting
    @Published private(set) var airPlayStatus: ConnectionStatus = .waiting

    private let bluetoothService: BluetoothHIDServicing
    private let airPlayStatusService: AirPlayStatusServicing
    private let assistiveTouchGuideService: AssistiveTouchGuideServicing
    private let inputMappingService: InputMappingServicing

    private var keyboardMonitor: Any?

    init(
        bluetoothService: BluetoothHIDServicing = BluetoothHIDService(),
        airPlayStatusService: AirPlayStatusServicing = AirPlayStatusService(),
        assistiveTouchGuideService: AssistiveTouchGuideServicing = AssistiveTouchGuideService(),
        inputMappingService: InputMappingServicing = InputMappingService()
    ) {
        self.bluetoothService = bluetoothService
        self.airPlayStatusService = airPlayStatusService
        self.assistiveTouchGuideService = assistiveTouchGuideService
        self.inputMappingService = inputMappingService
        syncStatuses()
    }

    func onAppear() {
        startKeyboardMonitoring()
        syncStatuses()
    }

    func onDisappear() {
        stopKeyboardMonitoring()
    }

    func reconnectTapped() {
        // TODO: Reconnect should drive the real Bluetooth/AirPlay state machine.
        print("TODO: Reconnect action is not implemented yet.")
        Task { @MainActor in
            await airPlayStatusService.refreshStatus()
            syncStatuses()
        }
    }

    func instructionsTapped() {
        // TODO: Replace this with a guided setup/in-app help flow.
        print("TODO: Open setup instructions is not implemented yet.")
        assistiveTouchGuideService.openGuide()
        syncStatuses()
    }

    func gitHubTapped() {
        // TODO: Wire this to the project repository once the canonical URL is final.
        print("TODO: Open GitHub is not implemented yet.")
    }

    func handleTap(at location: CGPoint, in size: CGSize) {
        inputMappingService.logTap(at: location, in: size)
    }

    func handleDrag(start: CGPoint, current: CGPoint, in size: CGSize) {
        inputMappingService.logDrag(start: start, current: current, in: size)
    }

    private func handleKeyPress(_ event: NSEvent) {
        let keyDescription = inputMappingService.keyDescription(for: event)
        inputMappingService.logKeyPress(keyDescription)
    }

    private func startKeyboardMonitoring() {
        guard keyboardMonitor == nil else { return }

        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyPress(event)
            return event
        }
    }

    private func stopKeyboardMonitoring() {
        guard let keyboardMonitor else { return }
        NSEvent.removeMonitor(keyboardMonitor)
        self.keyboardMonitor = nil
    }

    private func syncStatuses() {
        bluetoothStatus = bluetoothService.status
        assistiveTouchStatus = assistiveTouchGuideService.status
        airPlayStatus = airPlayStatusService.status
    }
}
