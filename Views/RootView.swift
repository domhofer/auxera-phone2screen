import AppKit
import Foundation
import SwiftUI

struct RootView: View {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @StateObject private var onboardingViewModel = OnboardingViewModel()
    @StateObject private var mirrorViewModel = MirrorViewModel()

    var body: some View {
        ZStack {
            background

            if hasCompletedOnboarding {
                MirrorScreenView(viewModel: mirrorViewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.99)))
            } else {
                onboardingView
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: hasCompletedOnboarding)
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
        currentStepView
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var currentStepView: some View {
        switch onboardingViewModel.currentStep {
        case .welcome:
            WelcomeView(
                onContinue: advanceOnboarding,
                onGitHub: openGitHub
            )
        case .pairIPhone:
            PairDeviceView(
                computerName: onboardingViewModel.localDevice.localizedName,
                pairingPhase: onboardingViewModel.bluetoothPairingPhase,
                onPrepareBluetooth: {
                    onboardingViewModel.prepareBluetoothTapped()
                },
                onBack: onboardingViewModel.goBack,
                onContinue: {
                    onboardingViewModel.markBluetoothPaired()
                    advanceOnboarding()
                }
            )
        case .useMacKeyboard:
            BluetoothKeyboardView(
                onBack: onboardingViewModel.goBack,
                onContinue: advanceOnboarding
            )
        case .enablePointerControl:
            AssistiveTouchView(
                onBack: onboardingViewModel.goBack,
                onContinue: advanceOnboarding
            )
        case .startScreenMirroring:
            AirPlaySetupView(
                targetName: onboardingViewModel.airPlayTargetName,
                onBack: onboardingViewModel.goBack,
                onContinue: advanceOnboarding
            )
        }
    }

    private func advanceOnboarding() {
        onboardingViewModel.goForward()

        if onboardingViewModel.isCompleted {
            hasCompletedOnboarding = true
        }
    }

    private func openGitHub() {
        let url = URL(string: "https://github.com/auxera-ai/auxera-phone2screen")!
        NSWorkspace.shared.open(url)
    }
}
