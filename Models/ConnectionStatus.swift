import SwiftUI

enum ConnectionStatus: String, CaseIterable, Identifiable {
    case idle
    case waiting
    case connecting
    case connected
    case unavailable
    case failed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .idle:
            return "Idle"
        case .waiting:
            return "Waiting"
        case .connecting:
            return "Connecting"
        case .connected:
            return "Connected"
        case .unavailable:
            return "Unavailable"
        case .failed:
            return "Failed"
        }
    }

    var tint: Color {
        switch self {
        case .idle, .waiting:
            return .secondary
        case .connecting:
            return .blue
        case .connected:
            return .green
        case .unavailable:
            return .orange
        case .failed:
            return .red
        }
    }

    var backgroundTint: Color {
        tint.opacity(0.16)
    }
}
