import AppKit
import Combine
import CoreGraphics
import Foundation
import Darwin
import ImageIO

@MainActor
protocol ScreenMirroringReceiverServicing: ObservableObject {
    var status: ConnectionStatus { get }
    var advertisedName: String { get }
    var latestFrame: CGImage? { get }
    func startAdvertising() async throws
    func stopAdvertising()
    func stopAdvertisingAndWait() async
}

private final class CommandOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        let current = data
        lock.unlock()
        return current
    }
}

@MainActor
final class ScreenMirroringReceiverService: NSObject, ScreenMirroringReceiverServicing {
    enum LaunchMode {
        case bridge
        case standaloneUxPlayTest
    }

    enum DecoderBackend {
        case gstreamer
        case ffmpeg
    }

    enum ReceiverState: Equatable, CustomStringConvertible {
        case idle
        case preparing(sessionID: String, port: Int)
        case advertising(sessionID: String, port: Int)
        case waitingForConnection(sessionID: String, port: Int)
        case streaming(sessionID: String, port: Int)
        case failed(reason: String)
        case stopping

        var description: String {
            switch self {
            case .idle:
                return "idle"
            case let .preparing(sessionID, port):
                return "preparing(sessionID: \(sessionID), port: \(port))"
            case let .advertising(sessionID, port):
                return "advertising(sessionID: \(sessionID), port: \(port))"
            case let .waitingForConnection(sessionID, port):
                return "waitingForConnection(sessionID: \(sessionID), port: \(port))"
            case let .streaming(sessionID, port):
                return "streaming(sessionID: \(sessionID), port: \(port))"
            case let .failed(reason):
                return "failed(reason: \(reason))"
            case .stopping:
                return "stopping"
            }
        }
    }

    @Published private(set) var status: ConnectionStatus = .idle
    @Published private(set) var receiverState: ReceiverState = .idle
    @Published private(set) var advertisedName: String
    @Published private(set) var latestFrame: CGImage?
    @Published private(set) var diagnosticMessages: [String] = []

    private let processingQueue = DispatchQueue(label: "ai.auxera.phone2screen.receiver.processing", qos: .userInitiated)
    private let safeUDPPortRange = 50_000...59_999
    private let launchMode: LaunchMode
    private let deviceIdentifier: String
    private let uxplayServerName: String

    private var activeSessionID: String?
    private var activeUDPPort: Int?
    private var activeSDPFileURL: URL?
    private var sessionStartedAt: Date?
    private var firstConnectionAt: Date?
    private var firstFrameAt: Date?
    private var uxplayPID: Int32?
    private var decoderPID: Int32?
    private var uxplayCommandDescription: String?
    private var decoderCommandDescription: String?

    private var uxplayProcess: Process?
    private var decoderProcess: Process?
    private var uxplayStdoutPipe: Pipe?
    private var uxplayStderrPipe: Pipe?
    private var decoderStdoutPipe: Pipe?
    private var decoderStderrPipe: Pipe?
    private var decoderStderrLogURL: URL?
    private var decoderStderrFileHandle: FileHandle?
    private var activeFrameFileURL: URL?
    private var frameFilePollTask: Task<Void, Never>?
    private var lastPolledFrameSize = 0
    private var decoderRelaunchInProgress = false
    private var publishedFrameLogCount = 0
    private var lastPublishedFrameAt: Date?
    private var videoByteBuffer = Data()
    private var expectedFrameByteCount: Int?
    private var expectedFrameSize: CGSize?
    private var receivedFrameCount = 0
    private var decoderReceivedByteCount = 0
    private var decoderLogLineCount = 0
    private var decoderOutputWatchdogTask: Task<Void, Never>?
    private var decoderVideoBuffer = DecoderVideoBuffer()
    private var activeDecoderBackend: DecoderBackend?
    private var decoderLaunchAttempted = false
    private var decoderRetryCount = 0
    private var decoderLaunchTask: Task<Void, Never>?
    private var resolvedUxPlayURL: URL?
    private var udpPacketMonitor = UDPPacketMonitor()
    private var uxplayStdoutLineBuffer = ""
    private var uxplayStderrLineBuffer = ""
    private var uxplayActivityWatchdogTask: Task<Void, Never>?
    private var isPerformingReceiverStartup = false
    private var isMirrorSessionActive = false
    private var decoderStdoutSerialTask: Task<Void, Never>?
    private var decoderLaunchedAt: Date?

    private var decoderProcessLabel: String {
        switch activeDecoderBackend {
        case .gstreamer:
            return "gst-launch"
        case .ffmpeg:
            return "ffmpeg"
        case .none:
            return "video decoder"
        }
    }
    private var waitingHeartbeatTask: Task<Void, Never>?
    private var didLogUxPlayCapabilities = false
    private var didLogGStreamerCapabilities = false

    private static let maxDecoderRetries = 1
    private static let decoderFirstFrameTimeoutSeconds: UInt64 = 120
    private static let minFramePublishInterval: TimeInterval = 1.0 / 30.0
    private static let defaultMirrorFrameSize = CGSize(width: 498, height: 1080)

    override init() {
        let standaloneRequested = ProcessInfo.processInfo.arguments.contains("--uxplay-standalone-test")
            || ProcessInfo.processInfo.environment["PHONE2SCREEN_UXPLAY_STANDALONE"] == "1"
        let localName = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = (localName?.isEmpty == false ? localName! : "This Mac")
        let asciiName = Self.asciiSafeServerName(from: resolvedName)

        self.launchMode = standaloneRequested ? .standaloneUxPlayTest : .bridge
        self.advertisedName = standaloneRequested ? "Phone2Screen Test" : "Phone2Screen - \(resolvedName)"
        self.uxplayServerName = standaloneRequested ? "Phone2Screen Test" : "Phone2Screen - \(asciiName)"
        self.deviceIdentifier = Self.makeDeviceIdentifier(from: resolvedName)

        super.init()
    }

    func startAdvertising() async throws {
        appendDiagnostic("startAdvertising() entered.")

        if let runningSessionID = activeSessionID, uxplayProcess?.isRunning == true {
            appendDiagnostic("Receiver already active for session \(runningSessionID). Ignoring duplicate start.")
            return
        }

        if isPerformingReceiverStartup {
            appendDiagnostic("Receiver startup already in progress. Ignoring duplicate start.")
            return
        }

        isPerformingReceiverStartup = true
        defer { isPerformingReceiverStartup = false }

        try await performReceiverStartup()
    }

    private func performReceiverStartup() async throws {
        appendDiagnostic("performReceiverStartup() entered.")

        await terminateStaleBridgeProcesses(keepingUxPlayPID: nil, keepingDecoderPID: nil)
        await waitForStaleBridgeExit(maxWaitNanoseconds: 2_000_000_000)

        if activeSessionID != nil {
            appendDiagnostic("Existing receiver session detected. Cleaning up before restart.")
            await cleanupCurrentSession(finalState: .idle)
        }

        let sessionID = Self.makeSessionID()
        activeSessionID = sessionID
        sessionStartedAt = Date()
        firstConnectionAt = nil
        firstFrameAt = nil
        uxplayPID = nil
        decoderPID = nil
        uxplayCommandDescription = nil
        decoderCommandDescription = nil
        latestFrame = nil
        videoByteBuffer.removeAll(keepingCapacity: false)
        expectedFrameByteCount = nil
        expectedFrameSize = nil
        receivedFrameCount = 0
        decoderLaunchAttempted = false
        decoderRetryCount = 0
        activeDecoderBackend = nil
        decoderLaunchTask?.cancel()
        decoderLaunchTask = nil
        resolvedUxPlayURL = nil
        isMirrorSessionActive = false
        decoderStdoutSerialTask?.cancel()
        decoderStdoutSerialTask = nil

        appendDiagnostic("Launch mode: \(launchMode == .standaloneUxPlayTest ? "standalone UxPlay test" : "AirPlay bridge")")
        logGStreamerCapabilitiesIfNeeded()

        let udpPort: Int?
        let sdpURL: URL?
        if launchMode == .bridge {
            let port = try findAvailableUDPPort()
            let sdp = try writeSDPFile(sessionID: sessionID, udpPort: port)
            udpPort = port
            sdpURL = sdp
            activeUDPPort = port
            activeSDPFileURL = sdp
            publishState(.preparing(sessionID: sessionID, port: port))
        } else {
            udpPort = nil
            sdpURL = nil
            publishState(.preparing(sessionID: sessionID, port: 0))
        }

        appendDiagnostic("Receiver startup requested.")
        appendDiagnostic("Receiver identity: \(advertisedName)")
        appendDiagnostic("Device ID: \(deviceIdentifier)")
        appendDiagnostic("Session ID: \(sessionID)")
        if let udpPort {
            appendDiagnostic("Allocated UDP port: \(udpPort)")
        }
        if let sdpURL {
            appendDiagnostic("SDP path: \(sdpURL.path)")
        }

        do {
            appendDiagnostic("Resolving runnable UxPlay binary...")
            let uxplayURL = try await resolveRunnableUxPlayBinary()
            resolvedUxPlayURL = uxplayURL
            appendDiagnostic("UxPlay binary ready. Launching AirPlay server...")

            switch launchMode {
            case .bridge:
                guard sdpURL != nil, let udpPort else {
                    throw NSError(domain: "Phone2Screen", code: 5, userInfo: [NSLocalizedDescriptionKey: "Bridge startup requires session UDP port and SDP file."])
                }
                _ = try resolveVideoDecoderBinary()
                appendDiagnostic("Starting UxPlay subprocess for session \(sessionID)...")
                try launchUxPlay(binaryURL: uxplayURL, sessionID: sessionID, udpPort: udpPort, mode: .bridge)
                appendManualCommandBlock(sessionID: sessionID, uxplayURL: uxplayURL)
                publishState(.waitingForConnection(sessionID: sessionID, port: udpPort))
                decoderLaunchAttempted = false
                decoderRetryCount = 0
                Task { await self.launchDecoderIfNeeded(sessionID: sessionID, reason: "UDP listener pre-warm at advertise") }
                appendDiagnostic("UxPlay is advertising. Video decoder pre-warm started on UDP \(udpPort).")
                scheduleWaitingHeartbeat(sessionID: sessionID)
                scheduleUxPlayActivityWatchdog(sessionID: sessionID)

            case .standaloneUxPlayTest:
                try launchUxPlay(binaryURL: uxplayURL, sessionID: sessionID, udpPort: nil, mode: .standaloneUxPlayTest)
                appendManualCommandBlock(sessionID: sessionID, uxplayURL: uxplayURL)
                publishState(.waitingForConnection(sessionID: sessionID, port: 0))
                appendDiagnostic("Standalone UxPlay test launched. Waiting for an incoming AirPlay session.")
            }
        } catch {
            appendDiagnostic("Receiver startup failed: \(error.localizedDescription)")
            await cleanupCurrentSession(finalState: .failed(reason: error.localizedDescription))
            throw error
        }
    }

    func stopAdvertising() {
        Task { await stopAdvertisingAndWait() }
    }

    func stopAdvertisingAndWait() async {
        isPerformingReceiverStartup = false
        await cleanupCurrentSession(finalState: .idle)
        await terminateStaleBridgeProcesses(keepingUxPlayPID: nil, keepingDecoderPID: nil)
        await waitForStaleBridgeExit(maxWaitNanoseconds: 3_000_000_000)
    }

    private func cleanupCurrentSession(finalState: ReceiverState) async {
        guard let sessionID = activeSessionID else {
            publishState(finalState)
            return
        }

        waitingHeartbeatTask?.cancel()
        waitingHeartbeatTask = nil
        decoderLaunchTask?.cancel()
        decoderLaunchTask = nil
        publishState(.stopping)
        let udpPort = activeUDPPort
        activeSessionID = nil

        await terminateProcess(uxplayProcess, label: "UxPlay", sessionID: sessionID)
        await terminateProcess(decoderProcess, label: decoderProcessLabel, sessionID: sessionID, udpPort: udpPort)

        clearSessionArtifacts()
        publishState(finalState)
    }

    private func forceStopCurrentSession(finalState: ReceiverState) {
        let sessionID = activeSessionID ?? "unknown"
        waitingHeartbeatTask?.cancel()
        waitingHeartbeatTask = nil
        decoderLaunchTask?.cancel()
        decoderLaunchTask = nil
        publishState(.stopping)
        activeSessionID = nil

        stopProcessNow(uxplayProcess, label: "UxPlay", sessionID: sessionID)
        stopProcessNow(decoderProcess, label: decoderProcessLabel, sessionID: sessionID)

        clearSessionArtifacts()
        publishState(finalState)
    }

    private func clearSessionArtifacts() {
        uxplayStdoutPipe?.fileHandleForReading.readabilityHandler = nil
        uxplayStderrPipe?.fileHandleForReading.readabilityHandler = nil
        decoderStdoutPipe?.fileHandleForReading.readabilityHandler = nil
        decoderStderrPipe?.fileHandleForReading.readabilityHandler = nil

        uxplayStdoutPipe = nil
        uxplayStderrPipe = nil
        decoderStdoutPipe = nil
        decoderStderrPipe = nil
        decoderStderrLogURL = nil
        decoderStderrFileHandle = nil
        frameFilePollTask?.cancel()
        frameFilePollTask = nil
        if let activeFrameFileURL {
            try? FileManager.default.removeItem(at: activeFrameFileURL)
        }
        activeFrameFileURL = nil
        lastPolledFrameSize = 0
        decoderRelaunchInProgress = false
        publishedFrameLogCount = 0
        lastPublishedFrameAt = nil
        uxplayProcess = nil
        decoderProcess = nil
        activeSessionID = nil
        activeUDPPort = nil
        sessionStartedAt = nil
        firstConnectionAt = nil
        firstFrameAt = nil
        uxplayPID = nil
        decoderPID = nil
        decoderLaunchedAt = nil
        uxplayCommandDescription = nil
        decoderCommandDescription = nil
        decoderLaunchAttempted = false
        decoderRetryCount = 0
        activeDecoderBackend = nil
        decoderLaunchTask?.cancel()
        decoderLaunchTask = nil
        decoderOutputWatchdogTask?.cancel()
        decoderOutputWatchdogTask = nil
        isMirrorSessionActive = false
        decoderStdoutSerialTask?.cancel()
        decoderStdoutSerialTask = nil
        resolvedUxPlayURL = nil
        receivedFrameCount = 0
        decoderReceivedByteCount = 0
        decoderLogLineCount = 0
        decoderVideoBuffer = DecoderVideoBuffer()
        udpPacketMonitor.stop()
        uxplayStdoutLineBuffer = ""
        uxplayStderrLineBuffer = ""
        uxplayActivityWatchdogTask?.cancel()
        uxplayActivityWatchdogTask = nil
        videoByteBuffer.removeAll(keepingCapacity: false)
        expectedFrameByteCount = nil
        expectedFrameSize = nil

        if let activeSDPFileURL {
            try? FileManager.default.removeItem(at: activeSDPFileURL)
        }
        activeSDPFileURL = nil
    }

    private func uxPlayBinaryCandidates() -> [URL] {
        var candidates: [URL] = []

        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("uxplay") {
            candidates.append(bundled)
        }

        if let srcRoot = ProcessInfo.processInfo.environment["SRCROOT"] {
            candidates.append(URL(fileURLWithPath: srcRoot).appendingPathComponent("ThirdParty/UxPlay/build/uxplay"))
        }

        let bundlePath = Bundle.main.bundleURL.path
        if let buildMarker = bundlePath.range(of: "/Build/Products/") {
            let projectRoot = String(bundlePath[..<buildMarker.lowerBound])
            candidates.append(URL(fileURLWithPath: projectRoot).appendingPathComponent("ThirdParty/UxPlay/build/uxplay"))
        }

        let cwdBuild = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("ThirdParty/UxPlay/build/uxplay")
        candidates.append(cwdBuild)

        var seen = Set<String>()
        return candidates.filter { url in
            guard seen.insert(url.path).inserted else { return false }
            return FileManager.default.isExecutableFile(atPath: url.path)
        }
    }

    private func resolveRunnableUxPlayBinary() async throws -> URL {
        let candidates = uxPlayBinaryCandidates()
        guard !candidates.isEmpty else {
            throw NSError(
                domain: "Phone2Screen",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "UxPlay binary not found in app resources or ThirdParty/UxPlay/build."]
            )
        }

        var lastError: String?
        for candidate in candidates {
            do {
                return try await ensureRunnableUxPlayBinary(candidate)
            } catch {
                lastError = error.localizedDescription
                appendDiagnostic("UxPlay candidate rejected (\(candidate.path)): \(error.localizedDescription)")
            }
        }

        throw NSError(
            domain: "Phone2Screen",
            code: 7,
            userInfo: [NSLocalizedDescriptionKey: lastError ?? "No runnable UxPlay binary found."]
        )
    }

    private func ensureRunnableUxPlayBinary(_ url: URL) async throws -> URL {
        let environment = childProcessEnvironment()
        if let result = await runUxPlayHelpCheck(at: url, environment: environment), result.exitCode == 0 {
            appendDiagnostic("UxPlay binary verified: \(url.path)")
            logUxPlayHelpIfNeeded(binaryURL: url, result: result)
            return url
        }

        appendDiagnostic("UxPlay smoke test failed for \(url.path). Applying adhoc codesign.")
        try adhocSign(binaryURL: url)

        guard let result = await runUxPlayHelpCheck(at: url, environment: environment), result.exitCode == 0 else {
            throw NSError(
                domain: "Phone2Screen",
                code: 8,
                userInfo: [NSLocalizedDescriptionKey: "UxPlay was killed immediately after launch (exit 9). Codesign did not help."]
            )
        }

        appendDiagnostic("UxPlay binary runnable after codesign: \(url.path)")
        logUxPlayHelpIfNeeded(binaryURL: url, result: result)
        return url
    }

    private func runUxPlayHelpCheck(at url: URL, environment: [String: String]) async -> (stdout: String, stderr: String, exitCode: Int32)? {
        await Task.detached(priority: .userInitiated) {
            try? Self.runCapturedCommand(
                binaryURL: url,
                arguments: ["-h"],
                environment: environment,
                timeoutSeconds: 5
            )
        }.value
    }

    private func adhocSign(binaryURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["--force", "--sign", "-", binaryURL.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw NSError(
                domain: "Phone2Screen",
                code: 9,
                userInfo: [NSLocalizedDescriptionKey: "codesign failed with status \(process.terminationStatus)."]
            )
        }
    }

    private func resolveGstLaunchBinary() throws -> URL {
        let candidates = [
            "/opt/homebrew/bin/gst-launch-1.0",
            "/usr/local/bin/gst-launch-1.0"
        ]

        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }

        if let resolved = try? shellLookup(name: "gst-launch-1.0"),
           FileManager.default.isExecutableFile(atPath: resolved.path) {
            return resolved
        }

        throw NSError(
            domain: "Phone2Screen",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "gst-launch-1.0 binary not found."]
        )
    }

    private func resolveFFmpegBinary() throws -> URL {
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg"
        ]

        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }

        if let resolved = try? shellLookup(name: "ffmpeg"),
           FileManager.default.isExecutableFile(atPath: resolved.path) {
            return resolved
        }

        throw NSError(
            domain: "Phone2Screen",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "ffmpeg binary not found."]
        )
    }

    private func resolveVideoDecoderBinary() throws -> (URL, DecoderBackend) {
        if let gstURL = try? resolveGstLaunchBinary() {
            return (gstURL, .gstreamer)
        }
        let ffmpegURL = try resolveFFmpegBinary()
        return (ffmpegURL, .ffmpeg)
    }

    private func shellLookup(name: String) throws -> URL {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = [name]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()

        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        let path = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            throw NSError(domain: "Phone2Screen", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unable to resolve \(name) on PATH."])
        }

        return URL(fileURLWithPath: path)
    }

    private func logUxPlayHelpIfNeeded(binaryURL: URL, result: (stdout: String, stderr: String, exitCode: Int32)) {
        guard !didLogUxPlayCapabilities else { return }
        didLogUxPlayCapabilities = true

        appendDiagnostic("UxPlay help command: \(binaryURL.path) -h")
        if !result.stdout.isEmpty {
            result.stdout.split(whereSeparator: \.isNewline).prefix(6).forEach { appendDiagnostic("UxPlay -h: \($0)") }
        }
        appendDiagnostic("UxPlay -h exit code: \(result.exitCode)")
        appendDiagnostic("UxPlay -h lists -vrtp: \(result.stdout.contains("-vrtp") || result.stderr.contains("-vrtp"))")
    }

    private func logGStreamerCapabilitiesIfNeeded() {
        guard !didLogGStreamerCapabilities else { return }
        didLogGStreamerCapabilities = true

        let launcherPath = "/opt/homebrew/bin/gst-launch-1.0"
        let inspectorPath = "/opt/homebrew/bin/gst-inspect-1.0"

        appendDiagnostic("GStreamer launcher exists: \(FileManager.default.isExecutableFile(atPath: launcherPath))")
        appendDiagnostic("GStreamer inspector exists: \(FileManager.default.isExecutableFile(atPath: inspectorPath))")

        guard FileManager.default.isExecutableFile(atPath: inspectorPath) else {
            appendDiagnostic("GStreamer plugin inspection skipped because gst-inspect-1.0 is unavailable.")
            return
        }

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let result = await MainActor.run { () -> String in
                guard let runtime = GStreamerRuntime.resolve() else {
                    return "GStreamer runtime preflight failed: plugin scanner not found."
                }

                self.appendDiagnostic("GStreamer scanner: \(runtime.pluginScanner)")
                self.appendDiagnostic("GStreamer plugin path: \(runtime.pluginPath)")
                self.appendDiagnostic("GStreamer library path: \(runtime.libraryPaths)")

                do {
                    let gstURL = try self.resolveGstLaunchBinary()
                    let check = try Self.runCapturedCommand(
                        binaryURL: gstURL,
                        arguments: ["--version"],
                        environment: runtime.processEnvironment(stderrLogURL: nil),
                        timeoutSeconds: 5
                    )
                    if check.exitCode == 0, check.stdout.localizedCaseInsensitiveContains("GStreamer") {
                        return "GStreamer preflight OK: \(check.stdout.split(whereSeparator: \.isNewline).first.map(String.init) ?? "ready")"
                    }
                    let detail = [check.stdout, check.stderr].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    return "GStreamer preflight failed (exit \(check.exitCode)): \(detail.prefix(240))"
                } catch {
                    return "GStreamer preflight failed: \(error.localizedDescription)"
                }
            }
            await MainActor.run {
                self.appendDiagnostic(result)
            }
        }
    }

    private func appendManualCommandBlock(sessionID: String, uxplayURL: URL) {
        do {
            appendDiagnostic("UxPlay command:\n\(manualUxPlayCommandBlock(binaryURL: uxplayURL, sessionID: sessionID, udpPort: activeUDPPort))")

            if let udpPort = activeUDPPort {
                let (decoderURL, backend) = try resolveVideoDecoderBinary()
                switch backend {
                case .gstreamer:
                    appendDiagnostic("Video decoder command (GStreamer):\n\(manualGStreamerCommandBlock(binaryURL: decoderURL, udpPort: udpPort))")
                case .ffmpeg:
                    if let sdpURL = activeSDPFileURL {
                        appendDiagnostic("Video decoder command (ffmpeg):\n\(manualFFmpegCommandBlock(binaryURL: decoderURL, sdpURL: sdpURL))")
                    }
                }
            } else {
                appendDiagnostic("Video decoder command: skipped in standalone UxPlay test mode.")
            }
        } catch {
            appendDiagnostic("Manual command block could not be generated: \(error.localizedDescription)")
        }
    }

    private func manualUxPlayCommandBlock(binaryURL: URL, sessionID: String, udpPort: Int?) -> String {
        switch launchMode {
        case .bridge:
            guard let udpPort else {
                return "Missing UDP port for session \(sessionID)."
            }
            return """
            \(binaryURL.path) -n "\(uxplayServerName)" -nh -vsync no -vrtp "config-interval=1 ! udpsink host=127.0.0.1 port=\(udpPort) sync=false async=false"
            """

        case .standaloneUxPlayTest:
            return """
            \(binaryURL.path) -n "\(uxplayServerName)" -nh
            """
        }
    }

    private func manualGStreamerCommandBlock(binaryURL: URL, udpPort: Int) -> String {
        """
        \(binaryURL.path) -q udpsrc port=\(udpPort) reuse=true buffer-size=524288 ! application/x-rtp,media=video,clock-rate=90000,encoding-name=H264,payload=96 ! rtpjitterbuffer latency=100 drop-on-latency=true ! rtph264depay ! h264parse config-interval=-1 ! vtdec ! videoconvert ! jpegenc quality=70 ! queue max-size-buffers=1 leaky=downstream ! fdsink fd=1 sync=false async=false
        """
    }

    private func manualFFmpegCommandBlock(binaryURL: URL, sdpURL: URL) -> String {
        """
        \(binaryURL.path) -hide_banner -loglevel info -nostdin -protocol_whitelist file,udp,rtp -fflags +nobuffer+genpts+discardcorrupt+igndts -flags low_delay -err_detect ignore_err -analyzeduration 5000000 -probesize 5000000 -max_delay 0 -i "\(sdpURL.path)" -an -pix_fmt bgra -fps_mode passthrough -f rawvideo pipe:1
        """
    }

    private func childProcessEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment

        let pluginPaths = [
            "/opt/homebrew/lib/gstreamer-1.0",
            "/usr/local/lib/gstreamer-1.0",
            "/Library/Frameworks/GStreamer.framework/Versions/Current/lib/gstreamer-1.0"
        ].filter { FileManager.default.fileExists(atPath: $0) }

        if !pluginPaths.isEmpty {
            env["GST_PLUGIN_SYSTEM_PATH_1_0"] = pluginPaths.joined(separator: ":")
        }

        let libraryPaths = [
            "/opt/homebrew/lib",
            "/opt/homebrew/opt/glib/lib",
            "/opt/homebrew/opt/gstreamer/lib",
            "/opt/homebrew/opt/gettext/lib",
            "/usr/local/lib"
        ].filter { FileManager.default.fileExists(atPath: $0) }

        if !libraryPaths.isEmpty {
            let prefix = libraryPaths.joined(separator: ":")
            if let existing = env["DYLD_LIBRARY_PATH"], !existing.isEmpty {
                env["DYLD_LIBRARY_PATH"] = "\(prefix):\(existing)"
            } else {
                env["DYLD_LIBRARY_PATH"] = prefix
            }
        }

        if FileManager.default.fileExists(atPath: "/opt/homebrew/lib/girepository-1.0") {
            env["GI_TYPELIB_PATH"] = "/opt/homebrew/lib/girepository-1.0"
        }

        let scannerCandidates = [
            "/opt/homebrew/libexec/gstreamer-1.0/gst-plugin-scanner",
            "/usr/local/libexec/gstreamer-1.0/gst-plugin-scanner"
        ]
        if let scanner = scannerCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            env["GST_PLUGIN_SCANNER"] = scanner
        }

        let pathPrefixes = ["/opt/homebrew/bin", "/usr/local/bin"]
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = (pathPrefixes + [existingPath]).joined(separator: ":")
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        return env
    }

    private struct GStreamerRuntime {
        let pluginScanner: String
        let pluginPath: String
        let libraryPaths: String

        static func resolve() -> GStreamerRuntime? {
            let candidates: [(prefix: String, brewRoot: String)] = [
                ("/opt/homebrew/opt/gstreamer", "/opt/homebrew"),
                ("/usr/local/opt/gstreamer", "/usr/local"),
            ]

            for candidate in candidates {
                let scanner = "\(candidate.prefix)/libexec/gstreamer-1.0/gst-plugin-scanner"
                guard FileManager.default.isExecutableFile(atPath: scanner) else { continue }

                let libraryPaths = [
                    "\(candidate.brewRoot)/lib",
                    "\(candidate.prefix)/lib",
                    "\(candidate.brewRoot)/opt/glib/lib",
                ].joined(separator: ":")

                return GStreamerRuntime(
                    pluginScanner: scanner,
                    pluginPath: "\(candidate.brewRoot)/lib/gstreamer-1.0",
                    libraryPaths: libraryPaths
                )
            }

            return nil
        }

        func processEnvironment(stderrLogURL: URL?) -> [String: String] {
            var env: [String: String] = [
                "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
                "HOME": ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory(),
                "LANG": "en_US.UTF-8",
                "GST_PLUGIN_SYSTEM_PATH_1_0": pluginPath,
                "GST_PLUGIN_SCANNER": pluginScanner,
                "DYLD_FALLBACK_LIBRARY_PATH": libraryPaths,
                "GST_DEBUG_NO_COLOR": "1",
            ]
            if let stderrLogURL {
                env["PHONE2SCREEN_GST_LOG"] = stderrLogURL.path
            }
            return env
        }
    }

    private func gstreamerProcessEnvironment(stderrLogURL: URL?) -> [String: String] {
        if let runtime = GStreamerRuntime.resolve() {
            return runtime.processEnvironment(stderrLogURL: stderrLogURL)
        }

        var env: [String: String] = [
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
            "HOME": ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory(),
            "LANG": "en_US.UTF-8",
            "GST_PLUGIN_SYSTEM_PATH_1_0": "/opt/homebrew/lib/gstreamer-1.0:/usr/local/lib/gstreamer-1.0",
            "GST_PLUGIN_SCANNER": "/opt/homebrew/opt/gstreamer/libexec/gstreamer-1.0/gst-plugin-scanner",
            "DYLD_FALLBACK_LIBRARY_PATH": "/opt/homebrew/lib:/opt/homebrew/opt/gstreamer/lib:/opt/homebrew/opt/glib/lib",
            "GST_DEBUG_NO_COLOR": "1",
        ]
        if let stderrLogURL {
            env["PHONE2SCREEN_GST_LOG"] = stderrLogURL.path
        }
        return env
    }

    private func resolveGstLaunchWrapper() -> URL? {
        if let bundled = Bundle.main.url(forResource: "run_gst_launch", withExtension: "sh") {
            return bundled
        }

        let devCandidate = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Scripts/run_gst_launch.sh")
        if FileManager.default.isExecutableFile(atPath: devCandidate.path) {
            return devCandidate
        }
        return nil
    }

    private func gstreamerArguments(udpPort: Int) -> [String] {
        [
            "-q",
            "udpsrc", "port=\(udpPort)", "reuse=true", "buffer-size=524288",
            "!", "application/x-rtp,media=video,clock-rate=90000,encoding-name=H264,payload=96",
            "!", "rtpjitterbuffer", "latency=100", "drop-on-latency=true",
            "!", "rtph264depay",
            "!", "h264parse", "config-interval=-1",
            "!", "vtdec",
            "!", "videoconvert",
            "!", "jpegenc", "quality=70",
            "!", "queue", "max-size-buffers=1", "leaky=downstream",
            "!", "fdsink", "fd=1", "sync=false", "async=false"
        ]
    }

    private func ffmpegArguments(sdpURL: URL) -> [String] {
        [
            "-hide_banner",
            "-loglevel", "info",
            "-nostdin",
            "-protocol_whitelist", "file,udp,rtp",
            "-fflags", "+nobuffer+genpts+discardcorrupt+igndts",
            "-flags", "low_delay",
            "-err_detect", "ignore_err",
            "-analyzeduration", "5000000",
            "-probesize", "5000000",
            "-max_delay", "0",
            "-i", sdpURL.path,
            "-an",
            "-pix_fmt", "bgra",
            "-fps_mode", "passthrough",
            "-f", "rawvideo",
            "pipe:1"
        ]
    }

    private nonisolated static func runCapturedCommand(
        binaryURL: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval? = nil
    ) throws -> (stdout: String, stderr: String, exitCode: Int32) {
        let process = Process()
        process.executableURL = binaryURL
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdoutBuffer = CommandOutputBuffer()
        let stderrBuffer = CommandOutputBuffer()

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            stdoutBuffer.append(data)
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            stderrBuffer.append(data)
        }

        try process.run()

        if let timeoutSeconds {
            let deadline = Date().addingTimeInterval(timeoutSeconds)
            while process.isRunning, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning {
                process.terminate()
                Thread.sleep(forTimeInterval: 0.1)
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        } else {
            process.waitUntilExit()
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil
        let capturedStdout = stdoutBuffer.snapshot()
        let capturedStderr = stderrBuffer.snapshot()

        return (
            stdout: String(decoding: capturedStdout, as: UTF8.self),
            stderr: String(decoding: capturedStderr, as: UTF8.self),
            exitCode: process.terminationStatus
        )
    }

    private func findAvailableUDPPort() throws -> Int {
        let lower = safeUDPPortRange.lowerBound
        let upper = safeUDPPortRange.upperBound
        let count = upper - lower + 1
        let start = Int.random(in: lower...upper)

        for offset in 0..<count {
            let candidate = lower + ((start - lower + offset) % count)
            if isUDPPortAvailable(candidate) {
                return candidate
            }
        }

        throw NSError(
            domain: "Phone2Screen",
            code: 4,
            userInfo: [NSLocalizedDescriptionKey: "No free UDP port found in \(lower)...\(upper)."]
        )
    }

    private func isUDPPortAvailable(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian

        let addressString = "127.0.0.1"
        addressString.withCString { pointer in
            _ = inet_pton(AF_INET, pointer, &address.sin_addr)
        }

        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { reboundPointer in
                Darwin.bind(fd, reboundPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        return bindResult == 0
    }

    private func writeSDPFile(sessionID: String, udpPort: Int) throws -> URL {
        let filename = "phone2screen-airplay-\(sessionID)"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(filename)
            .appendingPathExtension("sdp")

        let sdp = """
        v=0
        o=- 0 0 IN IP4 127.0.0.1
        s=Phone2Screen
        c=IN IP4 127.0.0.1
        t=0 0
        m=video \(udpPort) RTP/AVP 96
        a=rtpmap:96 H264/90000
        a=fmtp:96 packetization-mode=1
        a=recvonly
        """

        try sdp.write(to: url, atomically: true, encoding: .utf8)
        appendDiagnostic("Wrote SDP file for session \(sessionID) on port \(udpPort): \(url.path)")
        return url
    }

    private func launchUxPlay(binaryURL: URL, sessionID: String, udpPort: Int?, mode: LaunchMode) throws {
        let arguments: [String]
        switch mode {
        case .bridge:
            guard let udpPort else {
                throw NSError(domain: "Phone2Screen", code: 6, userInfo: [NSLocalizedDescriptionKey: "Bridge mode requires a UDP port."])
            }
            arguments = [
                "-n", uxplayServerName,
                "-nh",
                "-vsync", "no",
                "-vrtp", "config-interval=1 ! udpsink host=127.0.0.1 port=\(udpPort) sync=false async=false"
            ]
        case .standaloneUxPlayTest:
            arguments = [
                "-n", uxplayServerName,
                "-nh"
            ]
        }

        let process = Process()
        process.executableURL = binaryURL
        process.arguments = arguments
        process.environment = childProcessEnvironment()

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        uxplayStdoutPipe = stdoutPipe
        uxplayStderrPipe = stderrPipe

        attachReadablePipe(stdoutPipe, source: "UxPlay stdout", sessionID: sessionID) { [weak self] data in
            self?.consumeUxPlayLogData(data, sessionID: sessionID, source: "stdout")
        }

        attachReadablePipe(stderrPipe, source: "UxPlay stderr", sessionID: sessionID) { [weak self] data in
            self?.consumeUxPlayLogData(data, sessionID: sessionID, source: "stderr")
        }

        process.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                self?.handleUxPlayTermination(sessionID: sessionID, exitCode: terminated.terminationStatus)
            }
        }

        try process.run()
        uxplayProcess = process
        uxplayPID = process.processIdentifier
        uxplayCommandDescription = ([binaryURL.path] + arguments).joined(separator: " ")
        appendDiagnostic("UxPlay launched: \(binaryURL.path)")
        appendDiagnostic("UxPlay PID: \(process.processIdentifier)")
        appendDiagnostic("UxPlay command: \(uxplayCommandDescription ?? "")")
        appendDiagnostic("UxPlay manual command block:\n\(manualUxPlayCommandBlock(binaryURL: binaryURL, sessionID: sessionID, udpPort: udpPort))")
    }

    private func launchDecoder(
        binaryURL: URL,
        backend: DecoderBackend,
        sessionID: String,
        sdpURL: URL?,
        udpPort: Int
    ) async throws {
        activeDecoderBackend = backend
        let manualCommand: String
        let process = Process()
        if let nullInput = FileHandle(forReadingAtPath: "/dev/null") {
            process.standardInput = nullInput
        }

        switch backend {
        case .gstreamer:
            await decoderVideoBuffer.configureJPEGMode()
            appendDiagnostic("GStreamer JPEG output mode enabled (stdout pipe).")
            activeFrameFileURL = nil
            lastPolledFrameSize = 0
            publishedFrameLogCount = 0

            let gstArguments = gstreamerArguments(udpPort: udpPort)
            manualCommand = manualGStreamerCommandBlock(binaryURL: binaryURL, udpPort: udpPort)

            let stderrLogURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("phone2screen-gst-\(sessionID).log")
            try? FileManager.default.removeItem(at: stderrLogURL)
            FileManager.default.createFile(atPath: stderrLogURL.path, contents: nil)
            decoderStderrLogURL = stderrLogURL
            decoderStderrFileHandle = nil

            if let runtime = GStreamerRuntime.resolve() {
                appendDiagnostic("GStreamer scanner: \(runtime.pluginScanner)")
            } else {
                appendDiagnostic("GStreamer scanner not resolved. Decoder may fail to bind UDP port.")
            }

            appendDiagnostic("Launching GStreamer decoder directly: \(binaryURL.path)")

            let stdoutPipe = Pipe()
            process.executableURL = binaryURL
            process.arguments = gstArguments
            process.environment = gstreamerProcessEnvironment(stderrLogURL: stderrLogURL)
            process.standardOutput = stdoutPipe
            decoderStdoutPipe = stdoutPipe
            decoderStderrPipe = nil
            if let stderrHandle = FileHandle(forWritingAtPath: stderrLogURL.path) {
                stderrHandle.seekToEndOfFile()
                process.standardError = stderrHandle
                decoderStderrFileHandle = stderrHandle
            }
            attachDecoderStdoutPipe(stdoutPipe, sessionID: sessionID)

        case .ffmpeg:
            guard let sdpURL else {
                throw NSError(domain: "Phone2Screen", code: 7, userInfo: [NSLocalizedDescriptionKey: "ffmpeg decoder requires an SDP file."])
            }
            applyDetectedFrameSize(Self.defaultMirrorFrameSize)
            appendDiagnostic("Using default mirror frame size \(Int(Self.defaultMirrorFrameSize.width))x\(Int(Self.defaultMirrorFrameSize.height)) for ffmpeg output.")
            await decoderVideoBuffer.configureBGRAMode(size: Self.defaultMirrorFrameSize)
            manualCommand = manualFFmpegCommandBlock(binaryURL: binaryURL, sdpURL: sdpURL)

            process.executableURL = binaryURL
            process.arguments = ffmpegArguments(sdpURL: sdpURL)
            process.environment = childProcessEnvironment()

            let stdoutPipe = Pipe()
            process.standardOutput = stdoutPipe
            decoderStdoutPipe = stdoutPipe
            attachDecoderStdoutPipe(stdoutPipe, sessionID: sessionID)

            let stderrPipe = Pipe()
            process.standardError = stderrPipe
            decoderStderrPipe = stderrPipe
            let stderrLabel = "\(decoderProcessLabel) stderr"
            attachReadablePipe(stderrPipe, source: stderrLabel, sessionID: sessionID) { [weak self] data in
                self?.consumeDecoderLogData(data, sessionID: sessionID)
            }
        }

        process.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                self?.handleDecoderTermination(sessionID: sessionID, exitCode: terminated.terminationStatus)
            }
        }

        udpPacketMonitor.stop()
        appendDiagnostic("UDP packet monitor stopped so gst-launch owns port \(udpPort) exclusively.")

        try process.run()
        if let stdoutPipe = decoderStdoutPipe {
            stdoutPipe.fileHandleForWriting.closeFile()
        }
        decoderProcess = process
        decoderPID = process.processIdentifier
        decoderLaunchedAt = Date()
        let launchedPath = process.executableURL?.path ?? binaryURL.path
        decoderCommandDescription = ([launchedPath] + (process.arguments ?? [])).joined(separator: " ")
        appendDiagnostic("\(decoderProcessLabel) launched: \(launchedPath)")
        appendDiagnostic("\(decoderProcessLabel) PID: \(process.processIdentifier)")
        appendDiagnostic("\(decoderProcessLabel) command: \(decoderCommandDescription ?? "")")
        appendDiagnostic("\(decoderProcessLabel) manual command block:\n\(manualCommand)")
        scheduleDecoderOutputWatchdog(sessionID: sessionID, udpPort: udpPort)
        scheduleDecoderBindCheck(sessionID: sessionID, udpPort: udpPort)
    }

    private func scheduleDecoderBindCheck(sessionID: String, udpPort: Int) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 750_000_000)
            await MainActor.run {
                guard let self else { return }
                guard self.activeSessionID == sessionID else { return }
                let portBound = !self.isUDPPortAvailable(udpPort)
                self.appendDiagnostic("UDP port \(udpPort) after decoder launch: \(portBound ? "bound (gst-launch listener active)" : "still free (decoder failed to bind)")")
            }
        }
    }

    private func scheduleDecoderOutputWatchdog(sessionID: String, udpPort: Int) {
        decoderOutputWatchdogTask?.cancel()
        decoderOutputWatchdogTask = Task { [weak self] in
            let checkpoints: [UInt64] = [15, 45, Self.decoderFirstFrameTimeoutSeconds]
            for seconds in checkpoints {
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                await MainActor.run {
                    guard let self else { return }
                    guard self.activeSessionID == sessionID else { return }
                    guard self.isMirrorSessionActive else { return }
                    guard self.firstFrameAt == nil else { return }
                    guard self.decoderProcess?.isRunning == true else { return }

                    let frameBytes = self.decoderReceivedByteCount
                    self.appendDiagnostic("\(self.decoderProcessLabel) still waiting after \(seconds)s (\(frameBytes) stdout bytes).")
                    if seconds == 15 || seconds == Self.decoderFirstFrameTimeoutSeconds {
                        self.logRTPPacketSample(udpPort: udpPort)
                        self.appendGStreamerStderrTailIfNeeded()
                    }
                }
            }

            await MainActor.run {
                guard let self else { return }
                guard self.activeSessionID == sessionID else { return }
                guard self.isMirrorSessionActive else { return }
                guard self.firstFrameAt == nil else { return }
                guard self.decoderProcess?.isRunning == true else { return }

                if self.decoderReceivedByteCount == 0 {
                    self.appendDiagnostic("\(self.decoderProcessLabel) produced 0 bytes after \(Self.decoderFirstFrameTimeoutSeconds)s with no decoded frames.")
                    if self.decoderProcess?.isRunning != true {
                        Task { await self.relaunchDecoderDuringMirror(sessionID: sessionID, udpPort: udpPort) }
                    } else {
                        self.logUDPTransportSnapshot(reason: "decoder idle timeout")
                        self.appendDiagnostic("Decoder still running; likely no RTP from UxPlay. End mirror on iPhone and try again.")
                    }
                }
            }
        }
    }

    private func logRTPPacketSample(udpPort: Int) {
        let tcpdumpCandidates = ["/usr/sbin/tcpdump", "/sbin/tcpdump"]
        guard let tcpdumpPath = tcpdumpCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            appendDiagnostic("RTP probe skipped (tcpdump unavailable).")
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: tcpdumpPath)
        process.arguments = ["-n", "-c", "3", "-i", "lo0", "udp", "and", "port", "\(udpPort)"]
        if let nullOutput = FileHandle(forWritingAtPath: "/dev/null") {
            process.standardOutput = Pipe()
            process.standardError = nullOutput
        }

        do {
            try process.run()
            process.waitUntilExit()
            let output = (process.standardOutput as? Pipe)?
                .fileHandleForReading
                .readDataToEndOfFile() ?? Data()
            let text = String(decoding: output, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                appendDiagnostic("RTP probe on lo0:\(udpPort): no packets captured in sample window.")
            } else {
                appendDiagnostic("RTP probe on lo0:\(udpPort):\n\(text.prefix(500))")
            }
        } catch {
            appendDiagnostic("RTP probe failed: \(error.localizedDescription)")
        }
    }

    private func currentFrameFileSize() -> Int {
        guard let activeFrameFileURL else { return 0 }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: activeFrameFileURL.path),
              let size = attrs[.size] as? Int else { return 0 }
        return size
    }

    private func startFrameFilePoller(url: URL, sessionID: String) {
        frameFilePollTask?.cancel()
        frameFilePollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self else { return }
                guard self.activeSessionID == sessionID else { return }

                guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                      let size = attrs[.size] as? Int,
                      size > 0,
                      size != self.lastPolledFrameSize else { continue }

                guard let data = try? Data(contentsOf: url),
                      data.count >= 2,
                      data[0] == 0xFF,
                      data[1] == 0xD8 else { continue }

                self.lastPolledFrameSize = size
                if self.decoderReceivedByteCount == 0 {
                    let hex = data.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
                    self.appendDiagnostic("Video decoder first bytes (filesink): \(hex)")
                }
                self.decoderReceivedByteCount = size

                guard let image = Self.cgImage(fromJPEG: data) else {
                    self.appendDiagnostic("Received a JPEG frame that could not be decoded (\(data.count) bytes).")
                    continue
                }

                self.appendDiagnostic("JPEG frame decoded: \(image.width)x\(image.height) (\(data.count) bytes).")
                self.publishFrame(image, sessionID: sessionID)
            }
        }
    }

    private func attachDecoderStdoutPipe(_ pipe: Pipe, sessionID: String) {
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { [weak self] readableHandle in
            let data = readableHandle.availableData

            if data.isEmpty {
                readableHandle.readabilityHandler = nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard self.activeSessionID == sessionID else { return }
                    let byteCount = self.decoderReceivedByteCount
                    if byteCount == 0 {
                        self.appendDiagnostic("\(self.decoderProcessLabel) stdout EOF with 0 bytes (JPEG pipe disconnected — check launcher script stdout redirect).")
                    } else {
                        self.appendDiagnostic("\(self.decoderProcessLabel) stdout reached EOF after \(byteCount) bytes.")
                    }
                }
                return
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                let previous = self.decoderStdoutSerialTask
                self.decoderStdoutSerialTask = Task { [weak self] in
                    if let previous { await previous.value }
                    await self?.processDecoderStdoutChunk(data, sessionID: sessionID)
                }
            }
        }
    }

    private func processDecoderStdoutChunk(_ data: Data, sessionID: String) async {
        let result = await decoderVideoBuffer.ingest(data)

        let latestJPEG = result.jpegFrames.last
        let decodedJPEG: (image: CGImage, byteCount: Int)? = autoreleasepool {
            guard let jpegData = latestJPEG,
                  let image = Self.cgImage(fromJPEG: jpegData) else {
                return nil
            }
            return (image, jpegData.count)
        }

        let latestBGRA = result.bgraFrames.last
        let decodedBGRA: CGImage?
        if let frame = latestBGRA {
            decodedBGRA = Self.cgImage(fromBGRA: frame.data, size: frame.size)
        } else {
            decodedBGRA = nil
        }

        guard activeSessionID == sessionID else { return }

        if let hex = result.firstBytesHex {
            let ascii = Self.asciiPreview(fromHex: hex)
            appendDiagnostic("Video decoder first bytes: \(hex)\(ascii.isEmpty ? "" : " (\"\(ascii)\")")")
        }
        if decoderReceivedByteCount == 0, result.totalBytes > 0 {
            appendDiagnostic("Video decoder produced first \(data.count) bytes.")
        }
        decoderReceivedByteCount = result.totalBytes

        if let note = result.diagnosticsNote {
            appendDiagnostic(note)
        }

        if let decodedJPEG {
            publishFrame(decodedJPEG.image, sessionID: sessionID, jpegByteCount: decodedJPEG.byteCount)
        } else if let jpegData = latestJPEG {
            appendDiagnostic("Received a JPEG frame that could not be decoded (\(jpegData.count) bytes).")
        }

        if let decodedBGRA {
            publishFrame(decodedBGRA, sessionID: sessionID)
        } else if latestBGRA != nil {
            appendDiagnostic("Received a BGRA frame that could not be rendered.")
        }
    }

    private func attachReadablePipe(_ pipe: Pipe, source: String, sessionID: String, onData: @escaping @MainActor (Data) -> Void) {
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { [weak self] readableHandle in
            let data = readableHandle.availableData

            if data.isEmpty {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard self.activeSessionID == sessionID else { return }
                    self.appendDiagnostic("\(source) reached EOF for session \(sessionID).")
                }
                readableHandle.readabilityHandler = nil
                return
            }

            self?.processingQueue.async {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard self.activeSessionID == sessionID else { return }
                    onData(data)
                }
            }
        }
    }

    private func consumeUxPlayLogData(_ data: Data, sessionID: String, source: String) {
        guard activeSessionID == sessionID else { return }
        guard !data.isEmpty else { return }

        let chunk = String(decoding: data, as: UTF8.self)
        let bufferedText: String
        switch source {
        case "stdout":
            bufferedText = uxplayStdoutLineBuffer + chunk
            uxplayStdoutLineBuffer = ""
        case "stderr":
            bufferedText = uxplayStderrLineBuffer + chunk
            uxplayStderrLineBuffer = ""
        default:
            bufferedText = chunk
        }

        var lines = bufferedText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if !bufferedText.hasSuffix("\n"), let trailing = lines.popLast() {
            switch source {
            case "stdout":
                uxplayStdoutLineBuffer = trailing
            case "stderr":
                uxplayStderrLineBuffer = trailing
            default:
                break
            }
        }

        if lines.isEmpty, !uxplayStdoutLineBuffer.isEmpty || !uxplayStderrLineBuffer.isEmpty {
            appendDiagnostic("UxPlay \(source): received \(data.count) bytes (partial line buffered).")
        }

        for line in lines where !line.isEmpty {
            processUxPlayLogLine(line, sessionID: sessionID, source: source)
        }
    }

    private func processUxPlayLogLine(_ line: String, sessionID: String, source: String) {
        appendDiagnostic("UxPlay \(source): \(line)")

        if let mirrorSize = parseMirrorDimensions(from: line) {
            applyDetectedFrameSize(mirrorSize)
        }

        if line.localizedCaseInsensitiveContains("connection request") ||
            line.localizedCaseInsensitiveContains("client requested") ||
            line.localizedCaseInsensitiveContains("incoming connection") ||
            line.localizedCaseInsensitiveContains("accepted") {
            handleFirstConnection(sessionID: sessionID, sourceLine: line)
        }

        if line.localizedCaseInsensitiveContains("connection established") ||
            line.localizedCaseInsensitiveContains("mirror mode") ||
            line.localizedCaseInsensitiveContains("started video") ||
            line.localizedCaseInsensitiveContains("starting mirroring") ||
            line.localizedCaseInsensitiveContains("begin streaming") {
            publishStatus(.connecting)
            appendDiagnostic("Stream negotiation in progress for session \(sessionID).")
        }

        if line.localizedCaseInsensitiveContains("starting mirroring") {
            isMirrorSessionActive = true
            if decoderProcess?.isRunning == true, let udpPort = activeUDPPort {
                decoderLaunchAttempted = true
                scheduleDecoderOutputWatchdog(sessionID: sessionID, udpPort: udpPort)
                let bound = !isUDPPortAvailable(udpPort)
                appendDiagnostic("Decoder already warm for mirror (port \(udpPort) \(bound ? "bound" : "binding…")).")
            } else {
                prepareDecoderForMirror(sessionID: sessionID, reason: "mirror negotiation started")
            }
        }

        if line.localizedCaseInsensitiveContains("begin streaming") {
            isMirrorSessionActive = true
            appendDiagnostic("UxPlay is pushing H264 into rtph264pay → udpsink 127.0.0.1:\(activeUDPPort ?? 0).")
            if decoderProcess?.isRunning == true, let udpPort = activeUDPPort {
                decoderLaunchAttempted = true
                scheduleDecoderOutputWatchdog(sessionID: sessionID, udpPort: udpPort)
                let bound = !isUDPPortAvailable(udpPort)
                appendDiagnostic("Decoder process running (port \(udpPort) \(bound ? "bound" : "binding…")); waiting for first RTP/JPEG frame.")
            } else {
                prepareDecoderForMirror(sessionID: sessionID, reason: "UxPlay RTP active (decoder missing)")
            }
        }

        if line.localizedCaseInsensitiveContains("connection closed") ||
            line.localizedCaseInsensitiveContains("running is no longer true") {
            appendDiagnostic("UxPlay mirror session ended.")
            handleMirrorSessionEnded(sessionID: sessionID)
        }

        if line.localizedCaseInsensitiveContains("rejecting new connection") ||
            line.localizedCaseInsensitiveContains("lost connection") ||
            line.localizedCaseInsensitiveContains("error") {
            appendDiagnostic("UxPlay connection issue: \(line)")
        }
    }

    private func scheduleUxPlayActivityWatchdog(sessionID: String) {
        uxplayActivityWatchdogTask?.cancel()
        uxplayActivityWatchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            await MainActor.run {
                guard let self else { return }
                guard self.activeSessionID == sessionID else { return }
                guard self.firstConnectionAt == nil else { return }
                guard self.uxplayProcess?.isRunning == true else { return }
                self.appendDiagnostic("No UxPlay connection logs after 20s. iPhone may show AirPlay selected before mirror negotiation completes.")
                self.appendDiagnostic("If the iPhone stays on the checkmark, wait or tap Reconnect. UxPlay PID \(self.uxplayPID.map(String.init) ?? "unknown") is still running.")
            }

            try? await Task.sleep(nanoseconds: 40_000_000_000)
            await MainActor.run {
                guard let self else { return }
                guard self.activeSessionID == sessionID else { return }
                guard self.firstConnectionAt == nil else { return }
                guard self.uxplayProcess?.isRunning == true else { return }
                self.appendDiagnostic("Still no UxPlay connection after 60s. This is usually network discovery, firewall, or a stuck AirPlay handshake.")
            }
        }
    }

    private func handleMirrorSessionEnded(sessionID: String) {
        isMirrorSessionActive = false
        logDecoderBufferSnapshot(reason: "mirror ended")
        udpPacketMonitor.stop()

        decoderLaunchAttempted = false
        decoderRetryCount = 0
        decoderLaunchTask?.cancel()
        decoderLaunchTask = nil
        decoderOutputWatchdogTask?.cancel()
        decoderOutputWatchdogTask = nil
        waitingHeartbeatTask?.cancel()
        waitingHeartbeatTask = nil
        firstFrameAt = nil
        lastPublishedFrameAt = nil
        latestFrame = nil
        decoderReceivedByteCount = 0
        Task { await decoderVideoBuffer.configureJPEGMode() }

        if uxplayProcess?.isRunning == true, let port = activeUDPPort {
            publishState(.advertising(sessionID: sessionID, port: port))
            appendDiagnostic("Ready for another mirror attempt. Select \(advertisedName) on your iPhone.")
            Task { [weak self] in
                guard let self else { return }
                await self.stopDecoderOnly(sessionID: sessionID, udpPort: port)
                await MainActor.run {
                    self.decoderLaunchAttempted = false
                    self.decoderRetryCount = 0
                }
                await self.launchDecoderIfNeeded(sessionID: sessionID, reason: "listener pre-warm after mirror ended")
            }
        } else if decoderProcess?.isRunning == true, let port = activeUDPPort {
            Task { [weak self] in
                await self?.stopDecoderOnly(sessionID: sessionID, udpPort: port)
                await MainActor.run {
                    self?.decoderLaunchAttempted = false
                }
            }
        }
    }

    private func startUDPPacketMonitorIfNeeded(sessionID: String) {
        guard activeSessionID == sessionID else { return }
        guard let udpPort = activeUDPPort else { return }

        if udpPacketMonitor.isRunning {
            appendDiagnostic("UDP packet monitor already active on port \(udpPort).")
            return
        }

        let started = udpPacketMonitor.start(port: udpPort) { [weak self] snapshot in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.activeSessionID == sessionID else { return }
                self.appendDiagnostic("UDP monitor: \(snapshot.summary)")
            }
        }

        if started {
            appendDiagnostic("UDP packet monitor started on 127.0.0.1:\(udpPort) (SO_REUSEPORT).")
        } else {
            appendDiagnostic("UDP packet monitor failed to start on port \(udpPort).")
        }
    }

    private func logUDPTransportSnapshot(reason: String) {
        let monitorSnapshot = udpPacketMonitor.snapshot()
        var parts = [
            "monitor packets=\(monitorSnapshot.packets)",
            "monitor bytes=\(monitorSnapshot.bytes)"
        ]
        if let hex = monitorSnapshot.firstPacketHex {
            parts.append("first=\(hex)")
        }
        if let port = activeUDPPort {
            parts.append("portBound=\(!isUDPPortAvailable(port))")
        }
        appendDiagnostic("UDP transport [\(reason)]: \(parts.joined(separator: ", "))")
    }

    private func logDecoderBufferSnapshot(reason: String) {
        Task { [weak self] in
            guard let self else { return }
            let snapshot = await self.decoderVideoBuffer.diagnosticSnapshot()
            await MainActor.run {
                self.appendDiagnostic("Decoder buffer [\(reason)]: \(snapshot.summary)")
            }

            if let recovery = await self.decoderVideoBuffer.tryExtractRecoveryJPEG() {
                await MainActor.run {
                    self.appendDiagnostic("Attempting \(recovery.isComplete ? "complete" : "partial") JPEG decode (\(recovery.data.count) bytes).")
                }
                if let image = Self.cgImage(fromJPEG: recovery.data),
                   let sessionID = await MainActor.run(body: { self.activeSessionID }) {
                    await MainActor.run {
                        self.appendDiagnostic("\(recovery.isComplete ? "Recovered" : "Partial") JPEG decoded to \(image.width)x\(image.height).")
                        self.publishFrame(image, sessionID: sessionID)
                    }
                } else {
                    await MainActor.run {
                        self.appendDiagnostic("Recovery JPEG could not be decoded.")
                    }
                }
            }
        }
    }

    private func prepareDecoderForMirror(sessionID: String, reason: String) {
        guard activeSessionID == sessionID else { return }
        guard launchMode == .bridge else { return }

        decoderLaunchTask?.cancel()
        decoderOutputWatchdogTask?.cancel()
        decoderRetryCount = 0

        if decoderProcess?.isRunning == true, let udpPort = activeUDPPort {
            decoderLaunchAttempted = true
            scheduleDecoderOutputWatchdog(sessionID: sessionID, udpPort: udpPort)
            let bound = !isUDPPortAvailable(udpPort)
            appendDiagnostic("Reusing running \(decoderProcessLabel) for mirror (\(reason), port \(bound ? "bound" : "binding…")).")
            return
        }

        decoderLaunchAttempted = false
        scheduleDecoderLaunch(sessionID: sessionID, reason: reason, delayNanoseconds: 0)
    }

    private func scheduleDecoderLaunch(sessionID: String, reason: String, delayNanoseconds: UInt64 = 0) {
        decoderLaunchTask?.cancel()
        decoderLaunchTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            await self?.launchDecoderIfNeeded(sessionID: sessionID, reason: reason)
        }
    }

    private func handleFirstConnection(sessionID: String, sourceLine: String) {
        guard activeSessionID == sessionID else { return }
        if firstConnectionAt == nil {
            let now = Date()
            firstConnectionAt = now
            let timestamp = Self.iso8601Formatter.string(from: now)
            appendDiagnostic("First connection time: \(timestamp)")
            appendDiagnostic("Connection line: \(sourceLine)")
            publishStatus(.connecting)
            uxplayActivityWatchdogTask?.cancel()
            uxplayActivityWatchdogTask = nil
        }
    }

    private func launchDecoderIfNeeded(sessionID: String, reason: String) async {
        guard launchMode == .bridge else { return }
        guard activeSessionID == sessionID else { return }
        guard !decoderLaunchAttempted else { return }
        if let process = decoderProcess, process.isRunning {
            decoderLaunchAttempted = true
            return
        }
        guard let sdpURL = activeSDPFileURL, let udpPort = activeUDPPort else { return }

        if !isUDPPortAvailable(udpPort) {
            await waitForUDPPortRelease(udpPort: udpPort)
        }

        guard isUDPPortAvailable(udpPort) else {
            appendDiagnostic("UDP port \(udpPort) is not available for the video decoder. Use Reconnect to retry.")
            if isMirrorSessionActive {
                publishState(.failed(reason: "UDP port \(udpPort) unavailable"))
            }
            return
        }

        decoderLaunchAttempted = true
        appendDiagnostic("Launching video decoder (\(reason)).")

        do {
            let (decoderURL, backend) = try resolveVideoDecoderBinary()
            appendDiagnostic("Selected decoder backend: \(backend == .gstreamer ? "GStreamer" : "ffmpeg")")
            try await launchDecoder(
                binaryURL: decoderURL,
                backend: backend,
                sessionID: sessionID,
                sdpURL: sdpURL,
                udpPort: udpPort
            )
            if case let .waitingForConnection(id, port) = receiverState, id == sessionID {
                publishState(.advertising(sessionID: sessionID, port: port))
            }
        } catch {
            appendDiagnostic("Video decoder launch failed: \(error.localizedDescription)")
            publishState(.failed(reason: error.localizedDescription))
        }
    }

    private func relaunchDecoderDuringMirror(sessionID: String, udpPort: Int) async {
        guard activeSessionID == sessionID else { return }
        guard isMirrorSessionActive else { return }
        guard firstFrameAt == nil else { return }
        guard uxplayProcess?.isRunning == true else { return }
        guard decoderRetryCount < Self.maxDecoderRetries else { return }
        guard decoderProcess?.isRunning == true else { return }
        guard !decoderRelaunchInProgress else { return }

        decoderRelaunchInProgress = true
        defer { decoderRelaunchInProgress = false }

        decoderRetryCount += 1
        appendDiagnostic("Relaunching \(decoderProcessLabel) (\(decoderRetryCount)/\(Self.maxDecoderRetries)) because output stayed empty.")
        appendGStreamerStderrTailIfNeeded()
        await stopDecoderOnly(sessionID: sessionID, udpPort: udpPort)
        decoderLaunchAttempted = false
        decoderReceivedByteCount = 0
        lastPolledFrameSize = 0
        await launchDecoderIfNeeded(sessionID: sessionID, reason: "decoder relaunch after empty output")
    }

    private func stopDecoderOnly(sessionID: String, udpPort: Int? = nil) async {
        decoderOutputWatchdogTask?.cancel()
        decoderOutputWatchdogTask = nil
        frameFilePollTask?.cancel()
        frameFilePollTask = nil
        decoderStdoutPipe?.fileHandleForReading.readabilityHandler = nil
        decoderStderrPipe?.fileHandleForReading.readabilityHandler = nil
        appendGStreamerStderrTailIfNeeded()
        decoderStderrFileHandle?.closeFile()
        decoderStderrFileHandle = nil
        await terminateProcess(decoderProcess, label: decoderProcessLabel, sessionID: sessionID, udpPort: udpPort)
        decoderStdoutPipe = nil
        decoderStderrPipe = nil
        decoderProcess = nil
        decoderPID = nil

        if let udpPort {
            await waitForUDPPortRelease(udpPort: udpPort, keepingPID: nil)
        }
    }

    private func waitForUDPPortRelease(udpPort: Int, keepingPID: Int32? = nil) async {
        for attempt in 1...30 {
            if isUDPPortAvailable(udpPort) {
                if attempt > 1 {
                    appendDiagnostic("UDP port \(udpPort) released after \(attempt - 1) wait cycle(s).")
                }
                return
            }
            if attempt == 10 {
                forceReleaseUDPPort(udpPort, keepingPID: keepingPID)
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        forceReleaseUDPPort(udpPort, keepingPID: keepingPID)
        for attempt in 1...20 {
            if isUDPPortAvailable(udpPort) {
                appendDiagnostic("UDP port \(udpPort) released after forced cleanup.")
                return
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        appendDiagnostic("UDP port \(udpPort) still bound after decoder stop.")
    }

    private func forceReleaseUDPPort(_ port: Int, keepingPID: Int32? = nil) {
        let pids = Self.pidsBoundToUDPPort(port).filter { $0 != keepingPID }
        guard !pids.isEmpty else { return }
        appendDiagnostic("Force-releasing UDP port \(port): terminating \(pids.map(String.init).joined(separator: ", ")).")
        for pid in pids {
            kill(pid, SIGTERM)
        }
        usleep(200_000)
        for pid in pids where kill(pid, 0) == 0 {
            kill(pid, SIGKILL)
        }
    }

    private func appendGStreamerStderrTailIfNeeded() {
        guard let decoderStderrLogURL else { return }
        guard let data = try? Data(contentsOf: decoderStderrLogURL), !data.isEmpty else {
            appendDiagnostic("\(decoderProcessLabel) stderr log is empty.")
            return
        }
        let tail = String(decoding: data.suffix(4096), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tail.isEmpty else {
            appendDiagnostic("\(decoderProcessLabel) stderr log is empty.")
            return
        }
        appendDiagnostic("\(decoderProcessLabel) stderr tail:\n\(tail)")
    }

    private func scheduleWaitingHeartbeat(sessionID: String) {
        waitingHeartbeatTask?.cancel()
        waitingHeartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                await MainActor.run {
                    guard let self else { return }
                    guard self.activeSessionID == sessionID else { return }
                    guard self.firstFrameAt == nil else { return }

                    switch self.receiverState {
                    case .waitingForConnection, .advertising, .preparing:
                        if self.decoderProcess?.isRunning == true {
                            self.appendDiagnostic("Decoder is running (\(self.decoderReceivedByteCount) bytes received). Waiting for the first frame.")
                        } else {
                            self.appendDiagnostic("Still advertising. Select \(self.advertisedName) on your iPhone.")
                        }
                    case .failed:
                        self.appendDiagnostic("Receiver needs attention. Tap Reconnect to restart.")
                    default:
                        self.appendDiagnostic("Still waiting for the first video frame. Tap Reconnect if needed.")
                    }
                }
            }
        }
    }

    private func consumeDecoderLogData(_ data: Data, sessionID: String) {
        guard activeSessionID == sessionID else { return }

        let text = String(decoding: data, as: UTF8.self)
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            logDecoderLine(line)

            if line.localizedCaseInsensitiveContains("bind failed") || line.localizedCaseInsensitiveContains("could not bind") {
                appendDiagnostic("\(decoderProcessLabel) bind failed: \(line)")
            } else if line.localizedCaseInsensitiveContains("timed out") || line.localizedCaseInsensitiveContains("operation timed out") {
                appendDiagnostic("\(decoderProcessLabel) timeout: \(line)")
            } else if line.localizedCaseInsensitiveContains("invalid data found") {
                appendDiagnostic("\(decoderProcessLabel) invalid data: \(line)")
            } else if line.localizedCaseInsensitiveContains("option not found") {
                appendDiagnostic("\(decoderProcessLabel) invalid option: \(line)")
            } else if line.contains("Stream #") && line.contains("Video:") {
                appendDiagnostic("\(decoderProcessLabel) stream detected: \(line)")
            } else if line.localizedCaseInsensitiveContains("non-existing pps") || line.localizedCaseInsensitiveContains("no frame") {
                appendDiagnostic("\(decoderProcessLabel) decode warning: \(line)")
            }

            if let size = parseVideoSize(from: line) ?? parseGStreamerFrameSize(from: line) {
                applyDetectedFrameSize(size)
            }
        }
    }

    private func handleUxPlayTermination(sessionID: String, exitCode: Int32) {
        guard activeSessionID == sessionID else { return }

        uxplayStdoutPipe?.fileHandleForReading.readabilityHandler = nil
        uxplayStderrPipe?.fileHandleForReading.readabilityHandler = nil
        uxplayStdoutPipe = nil
        uxplayStderrPipe = nil
        uxplayProcess = nil
        uxplayPID = nil

        if exitCode == 0 {
            appendDiagnostic("UxPlay exited cleanly. Tap Reconnect to advertise again.")
            publishState(.failed(reason: "UxPlay stopped"))
        } else {
            appendDiagnostic("UxPlay exited with status \(exitCode). Tap Reconnect to restart.")
            publishState(.failed(reason: "UxPlay exited with status \(exitCode)"))
        }
    }

    private func handleDecoderTermination(sessionID: String, exitCode: Int32) {
        guard activeSessionID == sessionID else { return }

        decoderStdoutPipe?.fileHandleForReading.readabilityHandler = nil
        decoderStderrPipe?.fileHandleForReading.readabilityHandler = nil
        decoderStdoutPipe = nil
        decoderStderrPipe = nil
        decoderProcess = nil
        decoderPID = nil

        decoderStderrFileHandle?.closeFile()
        decoderStderrFileHandle = nil
        frameFilePollTask?.cancel()
        frameFilePollTask = nil

        if receivedFrameCount == 0,
           isMirrorSessionActive,
           uxplayProcess?.isRunning == true,
           decoderRetryCount < Self.maxDecoderRetries,
           !decoderRelaunchInProgress {
            decoderRetryCount += 1
            decoderLaunchAttempted = false
            appendDiagnostic("\(decoderProcessLabel) ended with 0 frames; retry \(decoderRetryCount)/\(Self.maxDecoderRetries).")
            if let udpPort = activeUDPPort {
                decoderLaunchTask = Task { @MainActor [weak self] in
                    await self?.waitForUDPPortRelease(udpPort: udpPort)
                    await self?.launchDecoderIfNeeded(sessionID: sessionID, reason: "retry after empty decoder run")
                }
            } else {
                scheduleDecoderLaunch(sessionID: sessionID, reason: "retry after empty decoder run")
            }
            return
        }

        let intentionalStop = decoderRelaunchInProgress || (exitCode == 15 && uxplayProcess?.isRunning == true && receivedFrameCount == 0)
        if intentionalStop {
            appendDiagnostic("\(decoderProcessLabel) stopped during retry/recovery (exit \(exitCode)). UxPlay keeps running.")
            return
        }

        if exitCode == 0 {
            if receivedFrameCount == 0 {
                appendDiagnostic("\(decoderProcessLabel) exited with 0 frames. UxPlay keeps running until Reconnect.")
                publishState(.failed(reason: "No video frames decoded"))
            } else {
                appendDiagnostic("\(decoderProcessLabel) exited cleanly. UxPlay keeps running until Reconnect.")
            }
        } else {
            appendDiagnostic("\(decoderProcessLabel) exited with status \(exitCode). Tap Reconnect to restart the bridge.")
            publishState(.failed(reason: "\(decoderProcessLabel) exited with status \(exitCode)"))
        }

        activeDecoderBackend = nil
    }

    private func logDecoderLine(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let isImportant = trimmed.localizedCaseInsensitiveContains("error")
            || trimmed.localizedCaseInsensitiveContains("warning")
            || trimmed.localizedCaseInsensitiveContains("failed")
            || trimmed.localizedCaseInsensitiveContains("could not")
            || trimmed.localizedCaseInsensitiveContains("no such element")
            || trimmed.localizedCaseInsensitiveContains("not-negotiated")
            || trimmed.localizedCaseInsensitiveContains("state-changed")
            || trimmed.localizedCaseInsensitiveContains("stream-start")
            || trimmed.localizedCaseInsensitiveContains("setting pipeline")
            || trimmed.localizedCaseInsensitiveContains("buffer")
            || trimmed.localizedCaseInsensitiveContains("udpsrc")
            || trimmed.localizedCaseInsensitiveContains("decodebin")
            || trimmed.contains("width=(int)")
            || trimmed.contains("Got message")

        if activeDecoderBackend == .gstreamer {
            decoderLogLineCount += 1
            if isImportant || decoderLogLineCount <= 400 {
                appendDiagnostic("\(decoderProcessLabel): \(trimmed)")
            }
            return
        }

        if trimmed.localizedCaseInsensitiveContains("bind failed") || trimmed.localizedCaseInsensitiveContains("could not bind") {
            appendDiagnostic("\(decoderProcessLabel) stderr: bind failed - \(trimmed)")
        } else if trimmed.localizedCaseInsensitiveContains("timed out") || trimmed.localizedCaseInsensitiveContains("operation timed out") {
            appendDiagnostic("\(decoderProcessLabel) stderr: timeout - \(trimmed)")
        } else if trimmed.localizedCaseInsensitiveContains("invalid data found") {
            appendDiagnostic("\(decoderProcessLabel) stderr: invalid data - \(trimmed)")
        } else {
            appendDiagnostic("\(decoderProcessLabel): \(trimmed)")
        }
    }

    private func consumeVideoBytes(_ data: Data, sessionID: String) {
        guard activeSessionID == sessionID else { return }
        guard !data.isEmpty else { return }

        if decoderReceivedByteCount == 0 {
            appendDiagnostic("Video decoder produced first \(data.count) bytes.")
        }
        decoderReceivedByteCount += data.count

        videoByteBuffer.append(data)

        inferFrameSizeIfNeeded()
        drainVideoFramesIfPossible()
    }

    private func inferFrameSizeIfNeeded() {
        guard expectedFrameSize == nil else { return }
        guard activeDecoderBackend == .ffmpeg else { return }

        let byteCount = videoByteBuffer.count
        let commonSizes = [
            CGSize(width: 498, height: 1080),
            CGSize(width: 888, height: 1920),
            CGSize(width: 750, height: 1334),
            CGSize(width: 390, height: 844),
            CGSize(width: 393, height: 852),
            CGSize(width: 430, height: 932)
        ]

        for size in commonSizes {
            let frameBytes = Int(size.width * size.height * 4)
            guard frameBytes > 0, byteCount >= frameBytes else { continue }
            applyDetectedFrameSize(size)
            appendDiagnostic("Inferred frame size after receiving \(byteCount) bytes: \(Int(size.width))x\(Int(size.height))")
            return
        }
    }

    private func publishStatus(_ newStatus: ConnectionStatus) {
        status = newStatus
    }

    private func publishState(_ newState: ReceiverState) {
        receiverState = newState

        switch newState {
        case .idle, .stopping:
            status = .idle
        case .preparing, .advertising, .waitingForConnection:
            status = .waiting
        case .streaming:
            status = .connected
        case .failed:
            status = .failed
        }
    }

    private func publishFrame(_ frame: CGImage, sessionID: String, jpegByteCount: Int? = nil) {
        guard activeSessionID == sessionID else { return }

        let now = Date()
        if firstFrameAt != nil,
           let lastPublishedFrameAt,
           now.timeIntervalSince(lastPublishedFrameAt) < Self.minFramePublishInterval {
            return
        }

        lastPublishedFrameAt = now
        latestFrame = frame
        receivedFrameCount += 1
        publishedFrameLogCount += 1

        if firstFrameAt == nil {
            firstFrameAt = now
            let timestamp = Self.iso8601Formatter.string(from: now)
            appendDiagnostic("First frame time: \(timestamp)")
            appendDiagnostic("First frame decoded: \(frame.width)x\(frame.height).")
            waitingHeartbeatTask?.cancel()
            waitingHeartbeatTask = nil
            publishState(.streaming(sessionID: sessionID, port: activeUDPPort ?? 0))
        } else if publishedFrameLogCount % 90 == 0 {
            let bytes = jpegByteCount.map(String.init) ?? "n/a"
            appendDiagnostic("Streaming \(frame.width)x\(frame.height) (\(bytes) bytes/frame, \(publishedFrameLogCount) frames).")
        }
    }

    private func terminateProcess(_ process: Process?, label: String, sessionID: String, udpPort: Int? = nil) async {
        let trackedPID = process?.processIdentifier
        if let process, process.isRunning {
            process.terminate()
            appendDiagnostic("\(label) terminate requested for session \(sessionID).")

            try? await Task.sleep(nanoseconds: 500_000_000)
            if process.isRunning {
                process.interrupt()
                appendDiagnostic("\(label) interrupt requested for session \(sessionID).")
                try? await Task.sleep(nanoseconds: 500_000_000)
            }

            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                appendDiagnostic("\(label) kill requested for session \(sessionID).")
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }

        if let trackedPID, kill(trackedPID, 0) == 0 {
            kill(trackedPID, SIGKILL)
            appendDiagnostic("\(label) follow-up kill for PID \(trackedPID).")
            try? await Task.sleep(nanoseconds: 250_000_000)
        }

        if let udpPort {
            forceReleaseUDPPort(udpPort, keepingPID: nil)
        }
    }

    private func stopProcessNow(_ process: Process?, label: String, sessionID: String) {
        guard let process, process.isRunning else { return }
        process.terminate()
        appendDiagnostic("\(label) terminate requested for session \(sessionID).")
    }

    private func terminateStaleBridgeProcesses(keepingUxPlayPID: Int32?, keepingDecoderPID: Int32?) async {
        let snapshot = await Self.findStaleBridgeProcessIDs(
            keepingUxPlayPID: keepingUxPlayPID,
            keepingDecoderPID: keepingDecoderPID
        )

        guard !snapshot.uxplay.isEmpty || !snapshot.decoder.isEmpty else {
            appendDiagnostic("Stale bridge cleanup: no orphaned uxplay/gst-launch processes found.")
            return
        }

        if !snapshot.uxplay.isEmpty {
            appendDiagnostic("Stale bridge cleanup: terminating \(snapshot.uxplay.count) uxplay process(es).")
            for pid in snapshot.uxplay {
                kill(pid, SIGTERM)
            }
        }

        if !snapshot.decoder.isEmpty {
            appendDiagnostic("Stale bridge cleanup: terminating \(snapshot.decoder.count) decoder process(es).")
            for pid in snapshot.decoder {
                kill(pid, SIGTERM)
            }
        }
    }

    private struct StaleBridgeSnapshot {
        let uxplay: [Int32]
        let decoder: [Int32]

        var isEmpty: Bool {
            uxplay.isEmpty && decoder.isEmpty
        }
    }

    private nonisolated static func findStaleBridgeProcessIDs(
        keepingUxPlayPID: Int32?,
        keepingDecoderPID: Int32?
    ) -> StaleBridgeSnapshot {
        let uxplayPatterns = [
            "Phone2Screen.app/Contents/Resources/uxplay -n Phone2Screen"
        ]
        let decoderPatterns = [
            "run_gst_launch.sh",
            "phone2screen-frame-",
            "phone2screen-gst-",
            "gst-launch.*udpsrc address=127.0.0.1 port=",
            "gst-launch.*udpsrc port=5",
            "gst-launch-1.0.*udpsrc port=5"
        ]

        var uxplay: Set<Int32> = []
        for pattern in uxplayPatterns {
            for pid in pgrepPIDs(matching: pattern) where pid != keepingUxPlayPID {
                uxplay.insert(pid)
            }
        }

        var decoder: Set<Int32> = []
        for pattern in decoderPatterns {
            for pid in pgrepPIDs(matching: pattern) where pid != keepingDecoderPID {
                decoder.insert(pid)
            }
        }

        return StaleBridgeSnapshot(
            uxplay: uxplay.sorted(),
            decoder: decoder.sorted()
        )
    }

    private nonisolated static func pidsBoundToUDPPort(_ port: Int) -> [Int32] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-n", "-P", "-iUDP:\(port)", "-t"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return []
        }

        process.waitUntilExit()
        guard process.terminationStatus == 0 || process.terminationStatus == 1 else {
            return []
        }

        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return output
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
    }

    private nonisolated static func pgrepPIDs(matching pattern: String) -> [Int32] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-f", pattern]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return []
        }

        process.waitUntilExit()
        guard process.terminationStatus == 0 || process.terminationStatus == 1 else {
            return []
        }

        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return output
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
    }

    private func waitForStaleBridgeExit(maxWaitNanoseconds: UInt64) async {
        let step: UInt64 = 100_000_000
        var waited: UInt64 = 0

        while waited < maxWaitNanoseconds {
            let remaining = await Self.findStaleBridgeProcessIDs(keepingUxPlayPID: nil, keepingDecoderPID: nil)
            if remaining.isEmpty { return }
            try? await Task.sleep(nanoseconds: step)
            waited += step
        }

        let stubborn = await Self.findStaleBridgeProcessIDs(keepingUxPlayPID: nil, keepingDecoderPID: nil)
        for pid in stubborn.uxplay {
            kill(pid, SIGKILL)
            appendDiagnostic("Force-killed stubborn uxplay PID \(pid).")
        }
        for pid in stubborn.decoder {
            kill(pid, SIGKILL)
            appendDiagnostic("Force-killed stubborn decoder PID \(pid).")
        }
    }

    private func appendDiagnostic(_ message: String) {
        diagnosticMessages.append(message)
        if diagnosticMessages.count > 256 {
            diagnosticMessages.removeFirst(diagnosticMessages.count - 256)
        }
        print(message)
    }

    private func applyDetectedFrameSize(_ size: CGSize) {
        guard expectedFrameSize != size else { return }

        if expectedFrameSize != nil {
            videoByteBuffer.removeAll(keepingCapacity: true)
        }

        expectedFrameSize = size
        expectedFrameByteCount = Int(size.width * size.height * 4)
        appendDiagnostic("Video decoder frame size detected: \(Int(size.width))x\(Int(size.height))")
        Task { await decoderVideoBuffer.configureBGRAMode(size: size) }
        drainVideoFramesIfPossible()
    }

    private func drainVideoFramesIfPossible() {
        guard let sessionID = activeSessionID else { return }
        guard let expectedFrameByteCount, let expectedFrameSize else { return }

        while videoByteBuffer.count >= expectedFrameByteCount {
            let frameBytes = videoByteBuffer.prefix(expectedFrameByteCount)
            videoByteBuffer.removeFirst(expectedFrameByteCount)

            let frameData = Data(frameBytes)
            guard let cgImage = Self.cgImage(fromBGRA: frameData, size: expectedFrameSize) else {
                appendDiagnostic("Received a video frame that could not be decoded.")
                continue
            }

            publishFrame(cgImage, sessionID: sessionID)
        }
    }

    private func parseVideoSize(from line: String) -> CGSize? {
        guard line.contains("Stream #"), line.contains("Video:") else { return nil }
        let lowercased = line.lowercased()
        guard lowercased.contains("h264") || lowercased.contains("h265") || lowercased.contains("hevc") else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"(\d{2,5})x(\d{2,5})"#) else { return nil }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              match.numberOfRanges == 3,
              let widthRange = Range(match.range(at: 1), in: line),
              let heightRange = Range(match.range(at: 2), in: line),
              let width = Double(line[widthRange]),
              let height = Double(line[heightRange])
        else {
            return nil
        }

        return CGSize(width: width, height: height)
    }

    private func parseGStreamerFrameSize(from line: String) -> CGSize? {
        guard let widthRegex = try? NSRegularExpression(pattern: #"width=\(int\)(\d{2,5})"#),
              let heightRegex = try? NSRegularExpression(pattern: #"height=\(int\)(\d{2,5})"#)
        else {
            return nil
        }

        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let widthMatch = widthRegex.firstMatch(in: line, range: range),
              let heightMatch = heightRegex.firstMatch(in: line, range: range),
              widthMatch.numberOfRanges == 2,
              heightMatch.numberOfRanges == 2,
              let widthRange = Range(widthMatch.range(at: 1), in: line),
              let heightRange = Range(heightMatch.range(at: 1), in: line),
              let width = Double(line[widthRange]),
              let height = Double(line[heightRange])
        else {
            return nil
        }

        return CGSize(width: width, height: height)
    }

    private func parseMirrorDimensions(from line: String) -> CGSize? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{3,4})x(\d{3,4})"#) else { return nil }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              match.numberOfRanges == 3,
              let widthRange = Range(match.range(at: 1), in: line),
              let heightRange = Range(match.range(at: 2), in: line),
              let width = Double(line[widthRange]),
              let height = Double(line[heightRange]),
              width >= 300, width <= 4096,
              height >= 300, height <= 4096
        else {
            return nil
        }

        return CGSize(width: width, height: height)
    }

    private nonisolated static func asciiPreview(fromHex hex: String) -> String {
        let bytes = hex.split(separator: " ").compactMap { UInt8($0, radix: 16) }
        guard !bytes.isEmpty else { return "" }
        let text = bytes.prefix(32).map { byte -> Character in
            (32...126).contains(byte) ? Character(UnicodeScalar(byte)) : "."
        }
        return String(text)
    }

    private nonisolated static func cgImage(fromJPEG data: Data) -> CGImage? {
        guard data.count >= 32,
              data[0] == 0xFF,
              data[1] == 0xD8,
              data[data.count - 2] == 0xFF,
              data[data.count - 1] == 0xD9 else {
            return nil
        }

        return autoreleasepool {
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
            guard CGImageSourceGetStatus(source) == .statusComplete else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
    }

    private nonisolated static func cgImage(fromBGRA data: Data, size: CGSize) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }

        let width = Int(size.width)
        let height = Int(size.height)
        let bytesPerRow = width * 4

        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private static func makeSessionID() -> String {
        UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    }

    private static func makeDeviceIdentifier(from seed: String) -> String {
        let bytes = Array(seed.utf8)
        var hash: UInt64 = 0xcbf29ce484222325

        for byte in bytes {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }

        let masked = hash & 0x0000_FFFF_FFFF_FFFF
        let hex = String(format: "%012llX", CUnsignedLongLong(masked))
        return stride(from: 0, to: hex.count, by: 2).map { index in
            let start = hex.index(hex.startIndex, offsetBy: index)
            let end = hex.index(start, offsetBy: 2)
            return String(hex[start..<end])
        }.joined(separator: ":")
    }

    private static func asciiSafeServerName(from seed: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 -_")
        let sanitized = seed.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let compacted = String(sanitized)
            .replacingOccurrences(of: #"[- ]{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return compacted.isEmpty ? "This Mac" : compacted
    }

    private static let iso8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private actor DecoderVideoBuffer {
    enum OutputMode {
        case jpeg
        case bgra
    }

    struct BGRAFrameChunk {
        let data: Data
        let size: CGSize
    }

    struct DiagnosticSnapshot {
        let totalBytes: Int
        let pendingBytes: Int
        let strippedPrefixBytes: Int
        let soiOffset: Int?
        let eoiOffset: Int?
        let asciiPrefix: String
        let hexHead: String
        let hexTail: String

        var summary: String {
            var parts = [
                "total=\(totalBytes)",
                "pending=\(pendingBytes)",
                "stripped=\(strippedPrefixBytes)"
            ]
            if let soiOffset { parts.append("SOI@\(soiOffset)") } else { parts.append("SOI=missing") }
            if let eoiOffset { parts.append("EOI@\(eoiOffset)") } else { parts.append("EOI=missing") }
            if !asciiPrefix.isEmpty { parts.append("prefix=\"\(asciiPrefix)\"") }
            parts.append("head=\(hexHead)")
            if !hexTail.isEmpty { parts.append("tail=\(hexTail)") }
            return parts.joined(separator: ", ")
        }
    }

    struct IngestResult {
        let totalBytes: Int
        let firstBytesHex: String?
        let diagnosticsNote: String?
        let jpegFrames: [Data]
        let bgraFrames: [BGRAFrameChunk]
    }

    private var buffer = Data()
    private var receivedByteCount = 0
    private var outputMode: OutputMode = .jpeg
    private var expectedFrameByteCount: Int?
    private var expectedFrameSize: CGSize?
    private var didLogFirstBytes = false
    private var hasSeenJPEGStream = false
    private var strippedPrefixBytes = 0
    private var lastDiagnosticsSignature: String?

    private static let maxJPEGFrameBytes = 1_048_576
    private static let maxPendingBufferWithoutSOI = 4_194_304

    var pendingBytes: Int {
        buffer.count
    }

    func totalBytes() -> Int {
        receivedByteCount
    }

    func configureJPEGMode() {
        outputMode = .jpeg
        expectedFrameByteCount = nil
        expectedFrameSize = nil
        buffer.removeAll(keepingCapacity: true)
        didLogFirstBytes = false
        hasSeenJPEGStream = false
        strippedPrefixBytes = 0
        lastDiagnosticsSignature = nil
    }

    func configureBGRAMode(size: CGSize) {
        outputMode = .bgra
        expectedFrameSize = size
        expectedFrameByteCount = Int(size.width * size.height * 4)
        buffer.removeAll(keepingCapacity: true)
        didLogFirstBytes = false
        hasSeenJPEGStream = false
        strippedPrefixBytes = 0
        lastDiagnosticsSignature = nil
    }

    func diagnosticSnapshot() -> DiagnosticSnapshot {
        makeSnapshot(strippedPrefixBytes: strippedPrefixBytes)
    }

    struct RecoveryJPEG {
        let data: Data
        let isComplete: Bool
    }

    func tryExtractRecoveryJPEG() -> RecoveryJPEG? {
        guard outputMode == .jpeg else { return nil }
        stripLeadingNonJPEGPrefix()
        if let range = Self.findNextJPEGRange(in: buffer) {
            let frame = Data(buffer[range])
            buffer.removeSubrange(range)
            return RecoveryJPEG(data: frame, isComplete: true)
        }
        guard let soi = Self.firstJPEGStartIndex(in: buffer) else { return nil }
        return RecoveryJPEG(data: Data(buffer[soi...]), isComplete: false)
    }

    func ingest(_ data: Data) -> IngestResult {
        var firstHex: String?
        if !didLogFirstBytes, !data.isEmpty {
            didLogFirstBytes = true
            firstHex = data.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
        }

        buffer.append(data)
        receivedByteCount += data.count

        var jpegFrames: [Data] = []
        var bgraFrames: [BGRAFrameChunk] = []

        var diagnosticsNote: String?
        switch outputMode {
        case .jpeg:
            if Self.firstJPEGStartIndex(in: buffer) != nil {
                hasSeenJPEGStream = true
            }

            let discarded = discardGstLaunchStatusTextIfNeeded()
            if discarded > 0 {
                strippedPrefixBytes += discarded
                if strippedPrefixBytes == discarded {
                    diagnosticsNote = "Discarded \(discarded) bytes of gst-launch status text from stdout."
                }
            }

            let stripped = stripLeadingNonJPEGPrefix()
            if stripped > 0 {
                strippedPrefixBytes += stripped
                if strippedPrefixBytes == stripped {
                    diagnosticsNote = "Stripped \(stripped) non-JPEG prefix bytes before first JPEG."
                }
            }

            trimOversizedPartialJPEGIfNeeded()

            while let range = Self.findNextJPEGRange(in: buffer) {
                let frame = Data(buffer[range])
                if frame.count <= Self.maxJPEGFrameBytes {
                    jpegFrames.append(frame)
                    hasSeenJPEGStream = true
                }
                buffer.removeSubrange(range)
            }

            trimOversizedPartialJPEGIfNeeded()

            if buffer.count > Self.maxPendingBufferWithoutSOI,
               Self.firstJPEGStartIndex(in: buffer) == nil {
                buffer.removeAll(keepingCapacity: true)
            }

        case .bgra:
            if expectedFrameByteCount == nil {
                let defaultSize = CGSize(width: 498, height: 1080)
                expectedFrameSize = defaultSize
                expectedFrameByteCount = Int(defaultSize.width * defaultSize.height * 4)
            }
            if let frameBytes = expectedFrameByteCount, let size = expectedFrameSize {
                while buffer.count >= frameBytes {
                    let chunk = buffer.prefix(frameBytes)
                    buffer.removeFirst(frameBytes)
                    bgraFrames.append(BGRAFrameChunk(data: Data(chunk), size: size))
                }
            }
        }

        return IngestResult(
            totalBytes: receivedByteCount,
            firstBytesHex: firstHex,
            diagnosticsNote: diagnosticsNote,
            jpegFrames: jpegFrames,
            bgraFrames: bgraFrames
        )
    }

    private func trimOversizedPartialJPEGIfNeeded() {
        guard !buffer.isEmpty else { return }

        if buffer.count >= 2, buffer[0] == 0xFF, buffer[1] == 0xD8 {
            if buffer.count > Self.maxJPEGFrameBytes,
               Self.jpegEndIndex(in: buffer, startingAt: 0) == nil {
                buffer.removeAll(keepingCapacity: true)
            }
            return
        }

        if hasSeenJPEGStream,
           buffer.count > Self.maxJPEGFrameBytes,
           Self.firstJPEGStartIndex(in: buffer) == nil {
            buffer.removeAll(keepingCapacity: true)
        }
    }

    private func stripLeadingNonJPEGPrefix() -> Int {
        guard let soi = Self.firstJPEGStartIndex(in: buffer), soi > 0 else { return 0 }
        buffer.removeFirst(soi)
        return soi
    }

    private func discardGstLaunchStatusTextIfNeeded() -> Int {
        guard !hasSeenJPEGStream else { return 0 }
        guard !buffer.isEmpty else { return 0 }
        guard Self.firstJPEGStartIndex(in: buffer) == nil else { return 0 }

        let prefix = buffer.prefix(24)
        let looksLikeGstStatus = prefix.starts(with: [0x53, 0x65, 0x74, 0x74, 0x69, 0x6E, 0x67]) // "Setting"
            || prefix.starts(with: [0x50, 0x69, 0x70, 0x65, 0x6C, 0x69, 0x6E, 0x65]) // "Pipeline"
            || prefix.starts(with: [0x52, 0x65, 0x64, 0x69, 0x73, 0x74, 0x72, 0x69]) // "Redistri"
            || prefix.starts(with: [0x4E, 0x65, 0x77, 0x20, 0x63, 0x6C, 0x6F, 0x63, 0x6B]) // "New clock"

        guard looksLikeGstStatus else { return 0 }

        let count = buffer.count
        buffer.removeAll(keepingCapacity: true)
        return count
    }

    private func makeSnapshot(strippedPrefixBytes: Int) -> DiagnosticSnapshot {
        let asciiPrefix = String(data: buffer.prefix(48), encoding: .ascii)?
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r") ?? ""
        let head = buffer.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
        let tail = buffer.count > 16
            ? buffer.suffix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
            : ""
        return DiagnosticSnapshot(
            totalBytes: receivedByteCount,
            pendingBytes: buffer.count,
            strippedPrefixBytes: strippedPrefixBytes,
            soiOffset: Self.firstJPEGStartIndex(in: buffer),
            eoiOffset: Self.firstJPEGEndIndex(in: buffer),
            asciiPrefix: asciiPrefix,
            hexHead: head,
            hexTail: tail
        )
    }

    private static func firstJPEGStartIndex(in buffer: Data) -> Int? {
        guard buffer.count >= 2 else { return nil }
        if buffer[0] == 0xFF, buffer[1] == 0xD8 {
            return 0
        }

        var index = 2
        while index < buffer.count - 1 {
            if buffer[index] == 0xFF, buffer[index + 1] == 0xD8 {
                return index
            }
            index += 1
        }
        return nil
    }

    private static func firstJPEGEndIndex(in buffer: Data) -> Int? {
        guard let soi = firstJPEGStartIndex(in: buffer) else { return nil }
        return jpegEndIndex(in: buffer, startingAt: soi)
    }

    private static func jpegEndIndex(in buffer: Data, startingAt soi: Int) -> Int? {
        guard soi + 4 <= buffer.count else { return nil }

        var search = soi + 2
        while search < buffer.count - 1 {
            if buffer[search] != 0xFF {
                search += 1
                continue
            }

            let marker = buffer[search + 1]
            if marker == 0x00 {
                search += 2
                continue
            }
            if marker == 0xD9 {
                return search + 2
            }
            if marker >= 0xD0, marker <= 0xD7 {
                search += 2
                continue
            }

            search += 1
        }

        return nil
    }

    private static func findNextJPEGRange(in buffer: Data) -> Range<Int>? {
        guard buffer.count >= 4 else { return nil }
        guard let start = firstJPEGStartIndex(in: buffer) else { return nil }
        guard let end = jpegEndIndex(in: buffer, startingAt: start), end > start else { return nil }
        return start..<end
    }
}

private final class UDPPacketMonitor: @unchecked Sendable {
    struct Snapshot {
        let packets: Int
        let bytes: Int
        let firstPacketHex: String?

        var summary: String {
            var parts = ["packets=\(packets)", "bytes=\(bytes)"]
            if let firstPacketHex { parts.append("first=\(firstPacketHex)") }
            return parts.joined(separator: ", ")
        }
    }

    private let queue = DispatchQueue(label: "ai.auxera.phone2screen.udp-monitor")
    private var socketFD: Int32 = -1
    private var monitorTask: Task<Void, Never>?
    private var packetsReceived = 0
    private var bytesReceived = 0
    private var firstPacketHex: String?
    private var didReportFirstPacket = false

    var isRunning: Bool {
        queue.sync { socketFD >= 0 }
    }

    func snapshot() -> Snapshot {
        queue.sync {
            Snapshot(
                packets: packetsReceived,
                bytes: bytesReceived,
                firstPacketHex: firstPacketHex
            )
        }
    }

    func start(port: Int, onFirstPacket: @escaping @Sendable (Snapshot) -> Void) -> Bool {
        stop()

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }

        var reuse = Int32(1)
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout.size(ofValue: reuse)))
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &reuse, socklen_t(MemoryLayout.size(ofValue: reuse)))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        _ = "127.0.0.1".withCString { inet_pton(AF_INET, $0, &address.sin_addr) }

        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { reboundPointer in
                Darwin.bind(fd, reboundPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        guard bindResult == 0 else {
            close(fd)
            return false
        }

        var timeout = timeval(tv_sec: 0, tv_usec: 200_000)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))

        queue.sync {
            socketFD = fd
            packetsReceived = 0
            bytesReceived = 0
            firstPacketHex = nil
            didReportFirstPacket = false
        }

        monitorTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            var buffer = [UInt8](repeating: 0, count: 65_536)

            while !Task.isCancelled {
                let currentFD: Int32 = self.queue.sync { self.socketFD }
                guard currentFD >= 0 else { return }

                let received = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
                    guard let base = rawBuffer.baseAddress else { return -1 }
                    return recvfrom(currentFD, base, rawBuffer.count, 0, nil, nil)
                }

                if received > 0 {
                    let packet = Data(buffer.prefix(received))
                    let reportSnapshot: Snapshot? = self.queue.sync {
                        packetsReceived += 1
                        bytesReceived += received
                        if firstPacketHex == nil {
                            firstPacketHex = packet.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
                        }
                        guard !didReportFirstPacket else { return nil }
                        didReportFirstPacket = true
                        return Snapshot(
                            packets: packetsReceived,
                            bytes: bytesReceived,
                            firstPacketHex: firstPacketHex
                        )
                    }
                    if let reportSnapshot {
                        onFirstPacket(reportSnapshot)
                    }
                } else if received == 0 {
                    break
                }
            }
        }

        return true
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil

        let fd: Int32 = queue.sync {
            let current = socketFD
            socketFD = -1
            packetsReceived = 0
            bytesReceived = 0
            firstPacketHex = nil
            didReportFirstPacket = false
            return current
        }

        if fd >= 0 {
            close(fd)
        }
    }
}
