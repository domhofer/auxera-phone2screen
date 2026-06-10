import AppKit
import SwiftUI

struct RootView: View {
    @StateObject private var onboardingViewModel = OnboardingViewModel()
    @StateObject private var mirrorViewModel = MirrorViewModel()

    var body: some View {
        ZStack {
            background

            if onboardingViewModel.isCompleted {
                MirrorScreenView(viewModel: mirrorViewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.99)))
            } else {
                onboardingView
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: onboardingViewModel.isCompleted)
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .windowBackgroundColor),
                Color.accentColor.opacity(0.08),
                Color(nsColor: .windowBackgroundColor)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var onboardingView: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Phone2Screen")
                    .font(.largeTitle.weight(.semibold))
                Text("A calm macOS shell for iPhone mirroring and control.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 12)

            VStack(alignment: .leading, spacing: 0) {
                currentStepView
            }
            .frame(maxWidth: 760)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.background)
                    .shadow(color: .black.opacity(0.08), radius: 30, x: 0, y: 14)
            )

            footer
        }
        .padding(32)
        .frame(maxWidth: 860)
    }

    @ViewBuilder
    private var currentStepView: some View {
        switch onboardingViewModel.currentStep {
        case .welcome:
            WelcomeView()
        case .pairDevice:
            PairDeviceView(computerName: onboardingViewModel.localDevice.localizedName)
        case .bluetoothKeyboard:
            BluetoothKeyboardView()
        case .assistiveTouch:
            AssistiveTouchView()
        case .airPlay:
            AirPlaySetupView(computerName: onboardingViewModel.localDevice.localizedName)
        }
    }

    private var footer: some View {
        HStack {
            Button("Back") {
                onboardingViewModel.goBack()
            }
            .buttonStyle(.bordered)
            .disabled(!onboardingViewModel.canGoBack)

            Spacer()

            Text("\(onboardingViewModel.stepIndex + 1) of \(onboardingViewModel.stepCount)")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button(onboardingViewModel.continueButtonTitle) {
                onboardingViewModel.goForward()
            }
            .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
        .frame(maxWidth: 760)
    }
}
