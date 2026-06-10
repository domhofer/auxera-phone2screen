import SwiftUI

@main
struct Phone2ScreenApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 980, minHeight: 760)
        }
        .windowResizability(.contentMinSize)
    }
}
