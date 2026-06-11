// FUTURE / EXPERIMENTAL
// Not part of the macOS MVP build.

import AppKit
import Combine
import CoreGraphics
import Foundation
import ImageIO
import Network

@MainActor
protocol ScreenReceiverServicing: ObservableObject {
    var connectionStatus: ConnectionStatus { get }
    var latestFrame: CGImage? { get }
    func start() async throws
    func stop()
}

@MainActor
final class ScreenReceiverService: NSObject, ScreenReceiverServicing {
    @Published private(set) var connectionStatus: ConnectionStatus = .idle
    @Published private(set) var latestFrame: CGImage?

    private let port: NWEndpoint.Port
    private let bonjourReceiverService: any BonjourReceiverServicing
    private let calibrationService: any CalibrationServicing

    private var listener: NWListener?
    private var connection: NWConnection?
    private var incomingBuffer = ""

    init(
        port: UInt16 = 9876,
        bonjourReceiverService: any BonjourReceiverServicing = BonjourReceiverService(),
        calibrationService: any CalibrationServicing = CalibrationService()
    ) {
        self.port = NWEndpoint.Port(rawValue: port)!
        self.bonjourReceiverService = bonjourReceiverService
        self.calibrationService = calibrationService
    }

    func start() async throws {
        guard listener == nil else { return }

        let listener = try NWListener(using: .tcp, on: port)
        bonjourReceiverService.advertise(
            on: listener,
            serviceName: Host.current().localizedName ?? "Phone2Screen Mac"
        )
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            Task { @MainActor in
                switch state {
                case .ready:
                    self.connectionStatus = .waiting
                    print("Receiver started on port \(self.port.rawValue)")
                case .failed(let error):
                    self.connectionStatus = .failed
                    print("Receiver failed: \(error.localizedDescription)")
                case .cancelled:
                    self.connectionStatus = .idle
                    print("Receiver stopped")
                default:
                    break
                }
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                self?.accept(connection)
            }
        }

        self.listener = listener
        connectionStatus = .waiting
        listener.start(queue: .main)
    }

    func stop() {
        connection?.cancel()
        connection = nil
        listener?.cancel()
        listener = nil
        incomingBuffer = ""
        bonjourReceiverService.stopAdvertising()
        connectionStatus = .idle
    }

    private func accept(_ connection: NWConnection) {
        self.connection?.cancel()
        self.connection = connection
        connectionStatus = .connecting

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            Task { @MainActor in
                switch state {
                case .ready:
                    self.connectionStatus = .connected
                    print("Client connected")
                    self.receive(on: connection)
                    self.sendHelloAck()
                case .failed(let error):
                    self.connectionStatus = .failed
                    self.connection = nil
                    print("Client connection failed: \(error.localizedDescription)")
                case .cancelled:
                    self.connectionStatus = .waiting
                    self.connection = nil
                    print("Client disconnected")
                default:
                    break
                }
            }
        }

        connection.start(queue: .main)
    }

    private func sendHelloAck() {
        let hello = WireMessage(kind: .hello, payload: "mac-ready", timestamp: Date().timeIntervalSince1970)
        guard let data = encode(message: hello) else { return }
        connection?.send(content: data, completion: .contentProcessed { _ in })
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }

            Task { @MainActor in
                if let data, !data.isEmpty {
                    self.consume(data)
                }

                if let error {
                    print("Receiver read error: \(error.localizedDescription)")
                    self.connectionStatus = .failed
                    return
                }

                if isComplete {
                    print("Receiver stream completed")
                    self.connectionStatus = .waiting
                    return
                }

                self.receive(on: connection)
            }
        }
    }

    private func consume(_ data: Data) {
        incomingBuffer += String(decoding: data, as: UTF8.self)

        while let lineBreak = incomingBuffer.firstIndex(of: "\n") {
            let line = String(incomingBuffer[..<lineBreak]).trimmingCharacters(in: .whitespacesAndNewlines)
            incomingBuffer.removeSubrange(...lineBreak)
            guard !line.isEmpty else { continue }
            handle(line: line)
        }
    }

    private func handle(line: String) {
        guard let message = decode(messageLine: line) else {
            print("Unrecognized transport line: \(line)")
            return
        }

        switch message.kind {
        case .hello:
            print("Hello message: \(message.payload ?? "empty")")
        case .frame:
            receiveFrame(payload: message.payload)
        case .calibration:
            receiveCalibration(payload: message.payload)
        case .keyboardCommand:
            print("Keyboard command placeholder received: \(message.payload ?? "empty")")
        }
    }

    private func receiveFrame(payload: String?) {
        guard
            let payload,
            let frameData = Data(base64Encoded: payload),
            let cgImage = cgImage(from: frameData)
        else {
            print("Frame received without decodable image payload")
            return
        }

        latestFrame = cgImage
        print("Frame received")
    }

    private func receiveCalibration(payload: String?) {
        guard
            let payload,
            let data = payload.data(using: .utf8),
            let measurement = try? JSONDecoder().decode(PointerCalibrationMeasurement.self, from: data)
        else {
            print("Calibration received without decodable measurement")
            return
        }

        calibrationService.store(measurement)
    }

    private func decode(messageLine: String) -> WireMessage? {
        guard let data = messageLine.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(WireMessage.self, from: data)
    }

    private func encode(message: WireMessage) -> Data? {
        try? JSONEncoder().encode(message).appending(0x0A)
    }

    private func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

private extension Data {
    func appending(_ byte: UInt8) -> Data {
        var copy = self
        copy.append(byte)
        return copy
    }
}
