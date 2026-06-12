import Foundation
import os

enum BLEHIDPairingLog {
    private static let logger = Logger(subsystem: "ai.auxera.phone2screen", category: "BLE-HID")
    private static let queue = DispatchQueue(label: "ai.auxera.phone2screen.ble-hid-log")

    private static var logFileURL: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = base.appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("Phone2Screen-ble.log")
    }

    static func pair(_ message: String) {
        let line = "[PAIR] \(message)"
        logger.info("\(line, privacy: .public)")
        print("BLE HID: \(line)")

        queue.async {
            let stamp = ISO8601DateFormatter().string(from: Date())
            let entry = "\(stamp) \(line)\n"
            guard let data = entry.data(using: .utf8) else { return }
            if FileManager.default.fileExists(atPath: logFileURL.path) {
                if let handle = try? FileHandle(forWritingTo: logFileURL) {
                    handle.seekToEndOfFile()
                    handle.write(data)
                    try? handle.close()
                }
            } else {
                try? data.write(to: logFileURL)
            }
        }
    }

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        print("BLE HID: \(message)")
    }

    static var logFilePath: String {
        logFileURL.path
    }
}