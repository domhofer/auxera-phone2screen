import AppKit
import SwiftUI

struct SetupWizardView<Content: View>: View {
    let stepIndex: Int
    let stepCount: Int
    let title: String
    let subtitle: String
    let isHeroTitle: Bool
    let showsBack: Bool
    let backTitle: String
    let continueTitle: String
    let onBack: () -> Void
    let onContinue: () -> Void
    let content: () -> Content

    init(
        stepIndex: Int,
        stepCount: Int,
        title: String,
        subtitle: String,
        isHeroTitle: Bool,
        showsBack: Bool,
        backTitle: String,
        continueTitle: String,
        onBack: @escaping () -> Void,
        onContinue: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.stepIndex = stepIndex
        self.stepCount = stepCount
        self.title = title
        self.subtitle = subtitle
        self.isHeroTitle = isHeroTitle
        self.showsBack = showsBack
        self.backTitle = backTitle
        self.continueTitle = continueTitle
        self.onBack = onBack
        self.onContinue = onContinue
        self.content = content
    }

    var body: some View {
        VStack(spacing: 24) {
            SetupStepHeaderView(
                stepIndex: stepIndex,
                stepCount: stepCount,
                title: title,
                subtitle: subtitle,
                isHeroTitle: isHeroTitle
            )

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(28)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.08), radius: 24, x: 0, y: 10)
            )

            SetupFooterView(
                showsBack: showsBack,
                backTitle: backTitle,
                continueTitle: continueTitle,
                onBack: onBack,
                onContinue: onContinue
            )
        }
        .frame(maxWidth: 920)
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
    }
}
