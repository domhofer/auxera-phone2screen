import Combine
import AppKit
import CoreGraphics
import Foundation

@MainActor
final class MirrorViewModel: ObservableObject {
    @Published private(set) var bluetoothStatus: ConnectionStatus = .waiting
    @Published private(set) var assistiveTouchStatus: ConnectionStatus = .waiting
    @Published private(set) var receiverStatus: ConnectionStatus = .waiting
    @Published private(set) var receiverAdvertisedName: String = ""
    @Published private(set) var receiverDiagnostics: [String] = []
    @Published private(set) var receiverLatestFrame: CGImage?

    private let screenProvider: any ScreenProvider
    private let receiverService: ScreenMirroringReceiverService
    private let bluetoothService: any BluetoothHIDServicing
    private let assistiveTouchGuideService: any AssistiveTouchGuideServicing
    private let inputMappingService: InputMappingServicing
    private let keyboardForwardingService: any KeyboardForwardingServicing

    init(
        screenProvider: any ScreenProvider = AirPlayInstructionService(),
        receiverService: ScreenMirroringReceiverService = ScreenMirroringReceiverService(),
        bluetoothService: any BluetoothHIDServicing = BluetoothHIDService(),
        assistiveTouchGuideService: any AssistiveTouchGuideServicing = AssistiveTouchGuideService(),
        inputMappingService: InputMappingServicing = InputMappingService(),
        keyboardForwardingService: any KeyboardForwardingServicing = KeyboardForwardingService()
    ) {
        self.screenProvider = screenProvider
        self.receiverService = receiverService
        self.bluetoothService = bluetoothService
        self.assistiveTouchGuideService = assistiveTouchGuideService
        self.inputMappingService = inputMappingService
        self.keyboardForwardingService = keyboardForwardingService

        bindReceiverService()
        refreshStatuses()
    }

    func onAppear() {
        Task { @MainActor in
            await bluetoothService.prepareBluetooth()
            do {
                try await receiverService.startAdvertising()
            } catch {
                print("Receiver startup failed: \(error.localizedDescription)")
            }
            refreshStatuses()
        }
    }

    func onDisappear() {
        bluetoothService.stop()
        receiverService.stopAdvertising()
        refreshStatuses()
    }

    func reconnectTapped() {
        Task { @MainActor in
            await bluetoothService.prepareBluetooth()
            do {
                try await receiverService.startAdvertising()
            } catch {
                print("Receiver restart failed: \(error.localizedDescription)")
            }
            refreshStatuses()
        }
    }

    func instructionsTapped() {
        let url = URL(string: "https://github.com/auxera-ai/auxera-phone2screen/blob/main/docs/receiver-research.md")!
        NSWorkspace.shared.open(url)
        assistiveTouchGuideService.openGuide()
        refreshStatuses()
    }

    func gitHubTapped() {
        let url = URL(string: "https://github.com/auxera-ai/auxera-phone2screen")!
        NSWorkspace.shared.open(url)
    }

    func handleTap(at location: CGPoint, in frame: CGRect) {
        inputMappingService.logTap(at: location, in: frame)
        let normalized = inputMappingService.normalizedPoint(point: location, in: frame)
        bluetoothService.sendMouseClick(location: normalized)
    }

    func handleDragStart(at location: CGPoint, in frame: CGRect) {
        inputMappingService.logDrag(start: location, current: location, in: frame)
        let normalized = inputMappingService.normalizedPoint(point: location, in: frame)
        bluetoothService.sendMouseMove(location: normalized)
    }

    func handleDragUpdate(start: CGPoint, current: CGPoint, in frame: CGRect) {
        inputMappingService.logDrag(start: start, current: current, in: frame)
        let normalized = inputMappingService.normalizedPoint(point: current, in: frame)
        bluetoothService.sendMouseMove(location: normalized)
    }

    func handleDragEnd(start: CGPoint, end: CGPoint, in frame: CGRect) {
        inputMappingService.logDrag(start: start, current: end, in: frame)
        let normalized = inputMappingService.normalizedPoint(point: end, in: frame)
        bluetoothService.sendMouseClick(location: normalized)
    }

    func handleKeyEvent(_ event: NSEvent) {
        let keyDescription = inputMappingService.keyDescription(for: event)
        keyboardForwardingService.forward(event: event)
        bluetoothService.sendKey(keyDescription)
        inputMappingService.logKeyPress(keyDescription)
    }

    func handleScroll(_ event: NSEvent) {
        inputMappingService.logScroll(deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY)
    }

    private func refreshStatuses() {
        bluetoothStatus = bluetoothService.status
        assistiveTouchStatus = assistiveTouchGuideService.status
    }

    private func bindReceiverService() {
        receiverService.$status
            .assign(to: &$receiverStatus)

        receiverService.$advertisedName
            .assign(to: &$receiverAdvertisedName)

        receiverService.$diagnosticMessages
            .assign(to: &$receiverDiagnostics)

        receiverService.$latestFrame
            .assign(to: &$receiverLatestFrame)
    }
}
