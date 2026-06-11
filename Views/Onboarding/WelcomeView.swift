import AppKit
import SwiftUI

struct WelcomeView: View {
    let onContinue: () -> Void
    let onGitHub: () -> Void

    var body: some View {
        SetupWizardView(
            stepIndex: 1,
            stepCount: 5,
            title: "Phone2Screen",
            subtitle: "Mirror and control your iPhone from your Mac.",
            isHeroTitle: true,
            showsBack: false,
            backTitle: "Back",
            continueTitle: "Get Started",
            onBack: {},
            onContinue: onContinue
        ) {
            VStack(alignment: .leading, spacing: 24) {
                HeroPreview()

                HStack(spacing: 10) {
                    badge("Open Source")
                    badge("No Jailbreak")
                    badge("Native macOS App")
                }

                Text("A calm native utility for mirrored iPhone control with no companion app and no jailbreak.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button("View on GitHub") {
                        onGitHub()
                    }
                    .buttonStyle(.bordered)

                    Spacer()
                }
            }
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
            )
    }
}

private struct HeroPreview: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill(Color(nsColor: .windowBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .overlay {
                VStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(red: 0.98, green: 0.37, blue: 0.33))
                            .frame(width: 9, height: 9)
                        Circle()
                            .fill(Color(red: 0.98, green: 0.75, blue: 0.18))
                            .frame(width: 9, height: 9)
                        Circle()
                            .fill(Color(red: 0.20, green: 0.84, blue: 0.38))
                            .frame(width: 9, height: 9)

                        Spacer()
                    }

                    ZStack {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.95, green: 0.97, blue: 1.0),
                                        Color(red: 0.84, green: 0.90, blue: 0.98)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay {
                            IPhoneFrameView()
                                .frame(width: 140)
                                .padding(.vertical, 24)
                        }
                            .padding(.horizontal, 26)
                            .padding(.vertical, 22)
                    }
                }
                .padding(18)
            }
            .frame(height: 320)
    }
}
