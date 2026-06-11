import SwiftUI

struct SetupFooterView: View {
    let showsBack: Bool
    let backTitle: String
    let continueTitle: String
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        HStack {
            if showsBack {
                Button(backTitle, action: onBack)
                    .buttonStyle(.bordered)
            }

            Spacer()

            Button(continueTitle, action: onContinue)
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)
        }
        .controlSize(.large)
    }
}
