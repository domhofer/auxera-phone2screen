import Combine
import AppKit
import CoreGraphics
import Foundation

@MainActor
final class MirrorViewModel: ObservableObject {
    @Published private(set) var bluetoothStatus: ConnectionStatus = .waiting
    @Published private(set) var bluetoothPhaseDescription = "Starting BLE HID peripheral…"
    @Published private(set) var assistiveTouchStatus: ConnectionStatus = .waiting
    @Published private(set) var assistiveTouchPhaseDescription = "AssistiveTouch must be On on iPhone"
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
    private var receiverStartupGeneration = 0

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
        bindAccessoryServices()
        refreshStatuses()
    }

    func onAppear() {
        receiverStartupGeneration += 1
        let generation = receiverStartupGeneration

        Task { @MainActor in
            await bluetoothService.prepareBluetooth()
        }

        Task { @MainActor in
            // Give SwiftUI one turn to paint before the receiver bootstrap starts.
            await Task.yield()
            guard generation == receiverStartupGeneration else { return }

            do {
                try await receiverService.startAdvertising()
            } catch {
                print("Receiver startup failed: \(error.localizedDescription)")
            }

            refreshStatuses()
        }
    }

    func reconnectTapped() {
        Task { @MainActor in
            await receiverService.stopAdvertisingAndWait()
            await bluetoothService.prepareBluetooth()
            await Task.yield()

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

    func handleMouseDelta(deltaX: CGFloat, deltaY: CGFloat, in frame: CGRect) {
        if let bluetooth = bluetoothService as? BluetoothHIDService {
            bluetooth.sendMouseDelta(deltaX: deltaX, deltaY: deltaY, in: frame)
        }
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

    func shutdown() {
        receiverStartupGeneration += 1
        bluetoothService.stop()
        receiverService.stopAdvertising()
        refreshStatuses()
    }

    private func refreshStatuses() {
        bluetoothStatus = bluetoothService.status
        assistiveTouchStatus = assistiveTouchGuideService.status
    }

    private func bindReceiverService() {
        receiverService.$status
            .receive(on: RunLoop.main)
            .assign(to: &$receiverStatus)

        receiverService.$advertisedName
            .receive(on: RunLoop.main)
            .assign(to: &$receiverAdvertisedName)

        receiverService.$diagnosticMessages
            .receive(on: RunLoop.main)
            .assign(to: &$receiverDiagnostics)

        receiverService.$latestFrame
            .receive(on: RunLoop.main)
            .sink { [weak self] frame in
                guard let self else { return }
                self.receiverLatestFrame = frame
                if let frame, let bluetooth = self.bluetoothService as? BluetoothHIDService {
                    bluetooth.updateSurfaceSize(CGSize(width: frame.width, height: frame.height))
                }
            }
            .store(in: &cancellables)
    }

    private var cancellables = Set<AnyCancellable>()

    private func bindAccessoryServices() {
        if let bluetooth = bluetoothService as? BluetoothHIDService {
            bluetooth.$status
                .receive(on: RunLoop.main)
                .sink { [weak self] status in
                    guard let self else { return }
                    self.bluetoothStatus = status
                    if status == .connected {
                        self.assistiveTouchGuideService.noteBluetoothHIDReady()
                    }
                }
                .store(in: &cancellables)

            bluetooth.$phaseDescription
                .receive(on: RunLoop.main)
                .assign(to: &$bluetoothPhaseDescription)
        }

        if let assistiveTouch = assistiveTouchGuideService as? AssistiveTouchGuideService {
            assistiveTouch.$status
                .receive(on: RunLoop.main)
                .sink { [weak self] status in
                    guard let self else { return }
                    self.assistiveTouchStatus = status
                    if status == .connected {
                        return
                    }
                    if self.bluetoothStatus == .connected {
                        self.assistiveTouchGuideService.noteBluetoothHIDReady()
                    }
                }
                .store(in: &cancellables)

            assistiveTouch.$phaseDescription
                .receive(on: RunLoop.main)
                .assign(to: &$assistiveTouchPhaseDescription)
        }
    }

    func confirmPointerDeviceConnected() {
        assistiveTouchGuideService.markPointerDeviceConnected()
    }
}
