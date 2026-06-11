import Combine
import CoreGraphics
import Foundation
import Network

@MainActor
protocol ScreenMirroringReceiverServicing: ObservableObject {
    var status: ConnectionStatus { get }
    var advertisedName: String { get }
    var latestFrame: CGImage? { get }
    func startAdvertising() async throws
    func stopAdvertising()
}

@MainActor
final class ScreenMirroringReceiverService: NSObject, ScreenMirroringReceiverServicing {
    @Published private(set) var status: ConnectionStatus = .idle
    @Published private(set) var advertisedName: String
    @Published private(set) var latestFrame: CGImage?
    @Published private(set) var diagnosticMessages: [String] = []

    private let listenerQueue = DispatchQueue(label: "ai.auxera.phone2screen.airplay.receiver")
    private let airPlayPort: NWEndpoint.Port = 7000
    private let raopPort: NWEndpoint.Port = 49152
    private let deviceIdentifier: String

    private var airPlayListener: NWListener?
    private var raopListener: NWListener?
    private var activeConnection: NWConnection?
    private var isAdvertising = false

    override init() {
        let localName = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = (localName?.isEmpty == false ? localName! : "This Mac")

        self.advertisedName = "Phone2Screen — \(resolvedName)"
        self.deviceIdentifier = Self.makeDeviceIdentifier(from: resolvedName)

        super.init()
    }

    func startAdvertising() async throws {
        guard !isAdvertising else {
            appendDiagnostic("AirPlay receiver advertisement already active.")
            return
        }

        status = .connecting
        appendDiagnostic("AirPlay receiver advertisement starting.")
        appendDiagnostic("Service name: \(advertisedName)")
        appendDiagnostic("Preparing Bonjour service types: _airplay._tcp, _raop._tcp")

        do {
            let airPlayListener = try makeListener(
                serviceType: "_airplay._tcp",
                port: airPlayPort,
                serviceName: advertisedName,
                txtRecord: makeAirPlayTXTRecord()
            )
            self.airPlayListener = airPlayListener

            let raopListener = try makeListener(
                serviceType: "_raop._tcp",
                port: raopPort,
                serviceName: raopServiceName,
                txtRecord: makeRAOPTXTRecord()
            )
            self.raopListener = raopListener

            isAdvertising = true
            status = .waiting
            appendDiagnostic("AirPlay receiver listeners started.")
        } catch {
            status = .failed
            appendDiagnostic("AirPlay receiver advertisement failed: \(error.localizedDescription)")
            tearDownListeners(resetStatus: false)
            throw error
        }
    }

    func stopAdvertising() {
        tearDownListeners(resetStatus: true)
    }

    private func tearDownListeners(resetStatus: Bool) {
        activeConnection?.cancel()
        activeConnection = nil

        airPlayListener?.cancel()
        airPlayListener = nil

        raopListener?.cancel()
        raopListener = nil

        isAdvertising = false
        if resetStatus {
            status = .idle
            appendDiagnostic("AirPlay receiver advertisement stopped.")
        }
    }

    private var raopServiceName: String {
        "\(deviceIdentifier.replacingOccurrences(of: ":", with: ""))@\(advertisedName)"
    }

    private func makeListener(
        serviceType: String,
        port: NWEndpoint.Port,
        serviceName: String,
        txtRecord: [String: Data]
    ) throws -> NWListener {
        let listener = try NWListener(using: .tcp, on: port)
        listener.service = NWListener.Service(
            name: serviceName,
            type: serviceType,
            domain: "local.",
            txtRecord: NetService.data(fromTXTRecord: txtRecord)
        )

        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }

            Task { @MainActor in
                switch state {
                case .ready:
                    self.appendDiagnostic("Published \(serviceType) on port \(port.rawValue).")
                case .failed(let error):
                    self.status = .failed
                    self.appendDiagnostic("Publishing failed for \(serviceType): \(error.localizedDescription)")
                case .cancelled:
                    self.appendDiagnostic("Publishing cancelled for \(serviceType).")
                default:
                    break
                }
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                self?.accept(connection, serviceType: serviceType)
            }
        }

        listener.start(queue: listenerQueue)
        appendDiagnostic("Listener created for \(serviceType) on port \(port.rawValue).")
        return listener
    }

    private func accept(_ connection: NWConnection, serviceType: String) {
        activeConnection?.cancel()
        activeConnection = connection
        status = .connecting
        appendDiagnostic("Incoming connection attempt on \(serviceType): \(describe(endpoint: connection.endpoint))")

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }

            Task { @MainActor in
                switch state {
                case .ready:
                    self.status = .connected
                    self.appendDiagnostic("Connection ready for \(serviceType).")
                case .failed(let error):
                    self.status = .failed
                    self.appendDiagnostic("Connection failed for \(serviceType): \(error.localizedDescription)")
                    self.activeConnection = nil
                case .cancelled:
                    self.appendDiagnostic("Connection cancelled for \(serviceType).")
                    self.activeConnection = nil
                    if self.isAdvertising {
                        self.status = .waiting
                    }
                default:
                    break
                }
            }
        }

        connection.start(queue: listenerQueue)
    }

    private func appendDiagnostic(_ message: String) {
        diagnosticMessages.append(message)
        if diagnosticMessages.count > 16 {
            diagnosticMessages.removeFirst(diagnosticMessages.count - 16)
        }
        print(message)
    }

    private func makeAirPlayTXTRecord() -> [String: Data] {
        [
            "deviceid": Data(deviceIdentifier.utf8),
            "features": Data("0x39f7".utf8),
            "model": Data("Phone2Screen1,1".utf8),
            "pw": Data("false".utf8),
            "srcvers": Data("130.14".utf8)
        ]
    }

    private func makeRAOPTXTRecord() -> [String: Data] {
        [
            "am": Data("Phone2Screen1,1".utf8),
            "ch": Data("2".utf8),
            "cn": Data("0,1,2,3".utf8),
            "da": Data("true".utf8),
            "et": Data("0,3,5".utf8),
            "md": Data("0,1,2".utf8),
            "pw": Data("false".utf8),
            "sf": Data("0x4".utf8),
            "sr": Data("44100".utf8),
            "ss": Data("16".utf8),
            "tp": Data("UDP".utf8),
            "txtvers": Data("1".utf8),
            "vn": Data("65537".utf8),
            "vs": Data("130.14".utf8)
        ]
    }

    private func describe(endpoint: NWEndpoint) -> String {
        switch endpoint {
        case .hostPort(let host, let port):
            return "\(host):\(port.rawValue)"
        case .service(let name, let type, let domain, _):
            return "\(name).\(type).\(domain)"
        default:
            return "\(endpoint)"
        }
    }

    private static func makeDeviceIdentifier(from seed: String) -> String {
        let bytes = Array(seed.utf8)
        var hash: UInt64 = 0xcbf29ce484222325

        for byte in bytes {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }

        let masked = hash & 0x00FF_FFFF_FFFF_FFFF
        let hex = String(format: "%012llX", CUnsignedLongLong(masked))
        return stride(from: 0, to: hex.count, by: 2).map { index in
            let start = hex.index(hex.startIndex, offsetBy: index)
            let end = hex.index(start, offsetBy: 2)
            return String(hex[start..<end])
        }.joined(separator: ":")
    }
}
