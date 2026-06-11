import Foundation

enum SetupStep: Int, CaseIterable, Identifiable {
    case welcome
    case pairIPhone
    case useMacKeyboard
    case enablePointerControl
    case startScreenMirroring

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .welcome:
            return "Welcome"
        case .pairIPhone:
            return "Pair iPhone"
        case .useMacKeyboard:
            return "Use your Mac Keyboard"
        case .enablePointerControl:
            return "Enable Pointer Control"
        case .startScreenMirroring:
            return "Start Screen Mirroring"
        }
    }

    var next: SetupStep? {
        switch self {
        case .welcome:
            return .pairIPhone
        case .pairIPhone:
            return .useMacKeyboard
        case .useMacKeyboard:
            return .enablePointerControl
        case .enablePointerControl:
            return .startScreenMirroring
        case .startScreenMirroring:
            return nil
        }
    }

    var previous: SetupStep? {
        switch self {
        case .welcome:
            return nil
        case .pairIPhone:
            return .welcome
        case .useMacKeyboard:
            return .pairIPhone
        case .enablePointerControl:
            return .useMacKeyboard
        case .startScreenMirroring:
            return .enablePointerControl
        }
    }

    var isLastStep: Bool {
        self == .startScreenMirroring
    }
}
