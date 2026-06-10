import Foundation

struct DeviceInfo: Identifiable, Equatable {
    let id = UUID()
    let localizedName: String

    init(localizedName: String = DeviceInfo.localComputerName) {
        self.localizedName = localizedName
    }

    static var localComputerName: String {
        Host.current().localizedName ?? "This Mac"
    }
}
