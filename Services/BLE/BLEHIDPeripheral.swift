import CoreBluetooth
import Foundation

enum BLEHIDConnectionPhase: Equatable, Sendable {
    case bluetoothUnavailable
    case idle
    case advertising
    case connected
}

final class BLEHIDPeripheral: NSObject, @unchecked Sendable {
    private let queue = DispatchQueue(label: "ai.auxera.phone2screen.ble-hid", qos: .userInitiated)
    private var peripheralManager: CBPeripheralManager!
    private var mouseInputCharacteristic: CBMutableCharacteristic?
    private var protocolMode: UInt8 = 0x01 // Report protocol (0x00 = Boot)
    private var useReportReferenceDescriptor = true
    private var hidServiceAdded = false
    private var hidServicePublished = false
    private var auxiliaryServicesAdded = false
    private var isAdvertising = false
    private var shouldAdvertiseWhenReady = false
    private var subscribedCentrals: [CBCentral] = []
    private var pendingReports: [Data] = []
    private var reportsSentCount = 0
    private var pairingReadCount = 0

    private(set) var phase: BLEHIDConnectionPhase = .idle
    private(set) var statusMessage = "Initializing Bluetooth…"
    var onPhaseChange: (@Sendable (BLEHIDConnectionPhase) -> Void)?
    var onStatusMessageChange: (@Sendable (String) -> Void)?

    override init() {
        super.init()
        BLEHIDPairingLog.pair("log file: \(BLEHIDPairingLog.logFilePath)")
        peripheralManager = CBPeripheralManager(
            delegate: self,
            queue: queue,
            options: [CBPeripheralManagerOptionShowPowerAlertKey: true]
        )
    }

    func startAdvertising() {
        queue.async { [weak self] in
            guard let self else { return }
            self.shouldAdvertiseWhenReady = true

            if self.isAdvertising {
                self.peripheralManager.stopAdvertising()
                self.isAdvertising = false
            }

            self.ensureHIDService()
            self.startAdvertisingIfPossible()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.shouldAdvertiseWhenReady = false
            self.peripheralManager.stopAdvertising()
            self.isAdvertising = false
            self.subscribedCentrals.removeAll()
            self.publishPhase(.idle)
        }
    }

    func sendMouseReport(buttons: UInt8, deltaX: Int8, deltaY: Int8) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.canSendReports else { return }
            self.pendingReports.append(self.buildReport(buttons: buttons, deltaX: deltaX, deltaY: deltaY))
            self.flushPendingReports()
        }
    }

    func sendMouseReportSequence(
        _ steps: [(UInt8, Int8, Int8)],
        pauseBeforeLast pauseCount: Int = 0,
        pauseDuration: TimeInterval = 0.025
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.canSendReports else { return }
            guard !steps.isEmpty else { return }

            let pauseIndex = pauseCount > 0 ? steps.count - pauseCount - 1 : -1

            for (index, step) in steps.enumerated() {
                self.enqueueAndWait(buttons: step.0, deltaX: step.1, deltaY: step.2)
                if pauseIndex >= 0, index == pauseIndex {
                    Thread.sleep(forTimeInterval: pauseDuration)
                }
            }

            BLEHIDPairingLog.info("sent pointer sequence (\(steps.count) reports)")
        }
    }

    private var canSendReports: Bool {
        mouseInputCharacteristic != nil && !subscribedCentrals.isEmpty
    }

    private var encryptedRead: CBAttributePermissions {
        [.readable, .readEncryptionRequired]
    }

    private var encryptedWrite: CBAttributePermissions {
        [.writeable, .writeEncryptionRequired]
    }

    private func buildReport(buttons: UInt8, deltaX: Int8, deltaY: Int8, wheel: Int8 = 0) -> Data {
        var report = Data(count: 4)
        report[0] = buttons
        report[1] = UInt8(bitPattern: deltaX)
        report[2] = UInt8(bitPattern: deltaY)
        report[3] = UInt8(bitPattern: wheel)
        return report
    }

    private func enqueueAndWait(buttons: UInt8, deltaX: Int8, deltaY: Int8) {
        let report = buildReport(buttons: buttons, deltaX: deltaX, deltaY: deltaY)
        while true {
            guard let characteristic = mouseInputCharacteristic else { return }
            if peripheralManager.updateValue(report, for: characteristic, onSubscribedCentrals: nil) {
                reportsSentCount += 1
                return
            }
            Thread.sleep(forTimeInterval: 0.002)
        }
    }

    private func flushPendingReports() {
        guard let characteristic = mouseInputCharacteristic else { return }

        while !pendingReports.isEmpty {
            let report = pendingReports[0]
            if peripheralManager.updateValue(report, for: characteristic, onSubscribedCentrals: nil) {
                pendingReports.removeFirst()
                reportsSentCount += 1
            } else {
                return
            }
        }
    }

    private func ensureHIDService() {
        guard !hidServiceAdded else { return }
        guard peripheralManager.state == .poweredOn else { return }

        let reportMapCharacteristic = CBMutableCharacteristic(
            type: BLEHIDConstants.reportMapUUID,
            properties: [.read],
            value: Data(BLEHIDReportMap.mouse),
            permissions: encryptedRead
        )

        let hidInformationCharacteristic = CBMutableCharacteristic(
            type: BLEHIDConstants.hidInformationUUID,
            properties: [.read],
            value: BLEHIDReportMap.hidInformationValue,
            permissions: encryptedRead
        )

        let protocolModeCharacteristic = CBMutableCharacteristic(
            type: BLEHIDConstants.protocolModeUUID,
            properties: [.read, .writeWithoutResponse],
            value: nil,
            permissions: [.readable, .readEncryptionRequired, .writeable, .writeEncryptionRequired]
        )

        let hidControlPointCharacteristic = CBMutableCharacteristic(
            type: BLEHIDConstants.hidControlPointUUID,
            properties: [.writeWithoutResponse],
            value: nil,
            permissions: encryptedWrite
        )

        let mouseInputCharacteristic = CBMutableCharacteristic(
            type: BLEHIDConstants.reportUUID,
            properties: [.read, .notify],
            value: nil,
            permissions: encryptedRead
        )
        if useReportReferenceDescriptor {
            let reportReferenceDescriptor = CBMutableDescriptor(
                type: BLEHIDConstants.reportReferenceDescriptorUUID,
                value: BLEHIDReportMap.inputReportReference
            )
            mouseInputCharacteristic.descriptors = [reportReferenceDescriptor]
        }
        self.mouseInputCharacteristic = mouseInputCharacteristic

        let hidService = CBMutableService(type: BLEHIDConstants.serviceUUID, primary: true)
        hidService.characteristics = [
            hidInformationCharacteristic,
            reportMapCharacteristic,
            protocolModeCharacteristic,
            hidControlPointCharacteristic,
            mouseInputCharacteristic
        ]

        BLEHIDPairingLog.pair(
            "adding HID service (descriptor=\(useReportReferenceDescriptor), encryption=required)"
        )
        peripheralManager.add(hidService)
        hidServiceAdded = true
    }

    private var batteryServiceAdded = false
    private var deviceInfoServiceAdded = false

    private func ensureAuxiliaryServices() {
        guard peripheralManager.state == .poweredOn else { return }

        if !batteryServiceAdded {
            BLEHIDPairingLog.pair("adding Battery service")
            peripheralManager.add(BLEHIDAuxiliaryServices.makeBatteryService())
            batteryServiceAdded = true
        }

        if !deviceInfoServiceAdded {
            BLEHIDPairingLog.pair("adding Device Information service")
            peripheralManager.add(BLEHIDAuxiliaryServices.makeDeviceInformationService())
            deviceInfoServiceAdded = true
        }

        auxiliaryServicesAdded = batteryServiceAdded && deviceInfoServiceAdded
    }

    private func resetHIDServiceState() {
        hidServiceAdded = false
        hidServicePublished = false
        auxiliaryServicesAdded = false
        batteryServiceAdded = false
        deviceInfoServiceAdded = false
        isAdvertising = false
        mouseInputCharacteristic = nil
        pairingReadCount = 0
    }

    private func startAdvertisingIfPossible() {
        guard shouldAdvertiseWhenReady else { return }
        guard peripheralManager.state == .poweredOn else { return }
        guard hidServicePublished else { return }
        guard !isAdvertising else { return }

        peripheralManager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [BLEHIDConstants.serviceUUID],
            CBAdvertisementDataLocalNameKey: BLEHIDConstants.localName,
            CBAdvertisementDataIsConnectable: true as NSNumber
        ])
    }

    private func publishPhase(_ newPhase: BLEHIDConnectionPhase) {
        guard phase != newPhase else { return }
        phase = newPhase
        let handler = onPhaseChange
        if let handler {
            DispatchQueue.main.async {
                handler(newPhase)
            }
        }
    }

    private func publishStatusMessage(_ message: String) {
        statusMessage = message
        BLEHIDPairingLog.info(message)
        let handler = onStatusMessageChange
        if let handler {
            DispatchQueue.main.async {
                handler(message)
            }
        }
    }

    private func managerStateDescription(_ state: CBManagerState) -> String {
        switch state {
        case .unknown:
            return "unknown"
        case .resetting:
            return "resetting"
        case .unsupported:
            return "unsupported"
        case .unauthorized:
            return "unauthorized"
        case .poweredOff:
            return "poweredOff"
        case .poweredOn:
            return "poweredOn"
        @unknown default:
            return "other(\(state.rawValue))"
        }
    }

    private func characteristicLabel(_ uuid: CBUUID) -> String {
        switch uuid {
        case BLEHIDConstants.hidInformationUUID:
            return "2A4A HID Information"
        case BLEHIDConstants.reportMapUUID:
            return "2A4B Report Map"
        case BLEHIDConstants.hidControlPointUUID:
            return "2A4C HID Control Point"
        case BLEHIDConstants.reportUUID:
            return "2A4D Report"
        case BLEHIDConstants.protocolModeUUID:
            return "2A4E Protocol Mode"
        case BLEHIDConstants.reportReferenceDescriptorUUID:
            return "2908 Report Reference"
        default:
            return uuid.uuidString
        }
    }

    private func sliceForRead(_ data: Data, offset: Int) -> Data? {
        guard offset >= 0 else { return nil }
        guard offset <= data.count else { return nil }
        return data.subdata(in: offset..<data.count)
    }

    private func dynamicValue(for characteristicUUID: CBUUID) -> Data? {
        switch characteristicUUID {
        case BLEHIDConstants.protocolModeUUID:
            return Data([protocolMode])
        case BLEHIDConstants.reportUUID:
            return BLEHIDReportMap.emptyMouseReport
        default:
            return nil
        }
    }

    private func respondToRead(_ request: CBATTRequest, peripheral: CBPeripheralManager) {
        let label = characteristicLabel(request.characteristic.uuid)

        if let cached = request.characteristic.value {
            guard let sliced = sliceForRead(cached, offset: request.offset) else {
                BLEHIDPairingLog.pair("invalid offset cached read uuid=\(label) offset=\(request.offset)")
                peripheral.respond(to: request, withResult: .invalidOffset)
                return
            }
            pairingReadCount += 1
            BLEHIDPairingLog.pair(
                "read #\(pairingReadCount) cached uuid=\(label) offset=\(request.offset) len=\(sliced.count)"
            )
            request.value = sliced
            peripheral.respond(to: request, withResult: .success)
            return
        }

        guard let fullValue = dynamicValue(for: request.characteristic.uuid) else {
            BLEHIDPairingLog.pair("unhandled read uuid=\(label) offset=\(request.offset)")
            peripheral.respond(to: request, withResult: .attributeNotFound)
            return
        }

        guard let sliced = sliceForRead(fullValue, offset: request.offset) else {
            BLEHIDPairingLog.pair("invalid offset read uuid=\(label) offset=\(request.offset)")
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }

        pairingReadCount += 1
        BLEHIDPairingLog.pair(
            "read #\(pairingReadCount) uuid=\(label) offset=\(request.offset) len=\(sliced.count)"
        )
        request.value = sliced
        peripheral.respond(to: request, withResult: .success)
    }
}

extension BLEHIDPeripheral: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        BLEHIDPairingLog.pair("manager state = \(managerStateDescription(peripheral.state))")

        switch peripheral.state {
        case .poweredOn:
            publishStatusMessage("Bluetooth ready — publishing encrypted HID service…")
            ensureHIDService()
            startAdvertisingIfPossible()
        case .resetting:
            peripheral.stopAdvertising()
            subscribedCentrals.removeAll()
            resetHIDServiceState()
            publishStatusMessage("Bluetooth is resetting — retrying shortly…")
            publishPhase(.idle)
        case .poweredOff:
            peripheral.stopAdvertising()
            subscribedCentrals.removeAll()
            resetHIDServiceState()
            publishStatusMessage("Bluetooth is off on this Mac — turn it on in System Settings → Bluetooth")
            publishPhase(.bluetoothUnavailable)
        case .unauthorized:
            peripheral.stopAdvertising()
            subscribedCentrals.removeAll()
            resetHIDServiceState()
            publishStatusMessage(
                "Bluetooth permission missing — System Settings → Privacy & Security → Bluetooth → allow Phone2Screen"
            )
            publishPhase(.bluetoothUnavailable)
        case .unsupported:
            peripheral.stopAdvertising()
            subscribedCentrals.removeAll()
            resetHIDServiceState()
            publishStatusMessage("This Mac does not support BLE peripheral (mouse) mode")
            publishPhase(.bluetoothUnavailable)
        case .unknown:
            publishStatusMessage("Waiting for Bluetooth…")
            publishPhase(.idle)
        @unknown default:
            publishStatusMessage("Waiting for Bluetooth…")
            publishPhase(.idle)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            let message = error.localizedDescription
            BLEHIDPairingLog.pair("didAdd \(service.uuid.uuidString) failed — \(message)")

            switch service.uuid {
            case BLEHIDConstants.batteryServiceUUID:
                batteryServiceAdded = false
                BLEHIDPairingLog.pair("Battery service skipped — continuing with HID only")
                return
            case BLEHIDConstants.deviceInfoServiceUUID:
                deviceInfoServiceAdded = false
                BLEHIDPairingLog.pair("Device Information service skipped — continuing with HID only")
                return
            case BLEHIDConstants.serviceUUID:
                break
            default:
                return
            }

            if useReportReferenceDescriptor {
                useReportReferenceDescriptor = false
                resetHIDServiceState()
                publishStatusMessage("HID retry without report descriptor…")
                ensureHIDService()
                return
            }

            resetHIDServiceState()
            publishStatusMessage("HID service failed: \(message)")
            publishPhase(.bluetoothUnavailable)
            return
        }

        switch service.uuid {
        case BLEHIDConstants.serviceUUID:
            hidServicePublished = true
            let descriptorNote = useReportReferenceDescriptor ? "with descriptor" : "minimal"
            BLEHIDPairingLog.pair("HID service published (\(descriptorNote))")
            ensureAuxiliaryServices()
            publishStatusMessage("HID ready (\(descriptorNote)) — advertising \(BLEHIDConstants.localName)")
            startAdvertisingIfPossible()
        case BLEHIDConstants.batteryServiceUUID:
            BLEHIDPairingLog.pair("Battery service published")
        case BLEHIDConstants.deviceInfoServiceUUID:
            BLEHIDPairingLog.pair("Device Information service published")
        default:
            BLEHIDPairingLog.pair("service published \(service.uuid.uuidString)")
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        queue.async { [weak self] in
            self?.flushPendingReports()
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        BLEHIDPairingLog.pair(
            "subscribe uuid=\(characteristicLabel(characteristic.uuid)) " +
            "central=\(central.identifier.uuidString.prefix(8))…"
        )

        guard characteristic.uuid == BLEHIDConstants.reportUUID else { return }

        if !subscribedCentrals.contains(where: { $0.identifier == central.identifier }) {
            subscribedCentrals.append(central)
        }

        publishStatusMessage(
            "iPhone verbunden — AssistiveTouch → Geräte → \(BLEHIDConstants.localName) wählen"
        )
        sendMouseReportSequence([(0, 2, 0), (0, -2, 0)])
        publishPhase(.connected)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        BLEHIDPairingLog.pair(
            "unsubscribe uuid=\(characteristicLabel(characteristic.uuid)) " +
            "central=\(central.identifier.uuidString.prefix(8))…"
        )

        guard characteristic.uuid == BLEHIDConstants.reportUUID else { return }

        subscribedCentrals.removeAll { $0.identifier == central.identifier }
        if subscribedCentrals.isEmpty {
            peripheral.stopAdvertising()
            isAdvertising = false
            pairingReadCount = 0
            startAdvertisingIfPossible()
            publishPhase(shouldAdvertiseWhenReady ? .advertising : .idle)
            publishStatusMessage("Getrennt — P2Screen erneut koppeln (vorher „vergessen“)")
        }
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            isAdvertising = false
            BLEHIDPairingLog.pair("advertising failed — \(error.localizedDescription)")
            publishStatusMessage("Advertising failed: \(error.localizedDescription)")
            publishPhase(.bluetoothUnavailable)
            return
        }

        isAdvertising = true
        pairingReadCount = 0
        BLEHIDPairingLog.pair("advertising started — tap P2Screen on iPhone now; expect [PAIR] read lines")
        publishStatusMessage(
            "P2Screen sichtbar — beim Koppeln muss die Konsole [PAIR] read zeigen. Log: ~/Library/Logs/Phone2Screen-ble.log"
        )
        publishPhase(.advertising)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        respondToRead(request, peripheral: peripheral)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            let label = characteristicLabel(request.characteristic.uuid)
            let hex = request.value?.map { String(format: "%02X", $0) }.joined(separator: " ") ?? "nil"
            BLEHIDPairingLog.pair("write uuid=\(label) value=\(hex)")

            switch request.characteristic.uuid {
            case BLEHIDConstants.protocolModeUUID:
                if let byte = request.value?.first {
                    protocolMode = byte
                    BLEHIDPairingLog.pair("protocol mode → \(byte == 0x00 ? "boot" : "report")")
                }
            case BLEHIDConstants.hidControlPointUUID:
                if let byte = request.value?.first, byte == 0x00 {
                    BLEHIDPairingLog.pair("host suspended input")
                }
            default:
                break
            }
            peripheral.respond(to: request, withResult: .success)
        }
    }
}