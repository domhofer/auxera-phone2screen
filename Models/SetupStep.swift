import Foundation

enum SetupStep: Int, CaseIterable, Identifiable {
    case welcome
    case pairDevice
    case bluetoothKeyboard
    case assistiveTouch
    case airPlay

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .welcome:
            return "Welcome"
        case .pairDevice:
            return "Pair Device"
        case .bluetoothKeyboard:
            return "Bluetooth Keyboard"
        case .assistiveTouch:
            return "AssistiveTouch Setup"
        case .airPlay:
            return "AirPlay Setup"
        }
    }

    var next: SetupStep? {
        switch self {
        case .welcome:
            return .pairDevice
        case .pairDevice:
            return .bluetoothKeyboard
        case .bluetoothKeyboard:
            return .assistiveTouch
        case .assistiveTouch:
            return .airPlay
        case .airPlay:
            return nil
        }
    }

    var previous: SetupStep? {
        switch self {
        case .welcome:
            return nil
        case .pairDevice:
            return .welcome
        case .bluetoothKeyboard:
            return .pairDevice
        case .assistiveTouch:
            return .bluetoothKeyboard
        case .airPlay:
            return .assistiveTouch
        }
    }

    var isLastStep: Bool {
        self == .airPlay
    }
}
