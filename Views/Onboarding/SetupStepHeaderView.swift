import SwiftUI

struct SetupStepHeaderView: View {
    let stepIndex: Int
    let stepCount: Int
    let title: String
    let subtitle: String
    let isHeroTitle: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("STEP \(stepIndex) OF \(stepCount)")
                    .font(.caption.weight(.semibold))
                    .tracking(0.18)
                    .foregroundStyle(.secondary)

                progressBar
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(
                        isHeroTitle
                        ? .system(size: 36, weight: .semibold, design: .default)
                        : .system(size: 30, weight: .semibold, design: .default)
                    )
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var progressBar: some View {
        HStack(spacing: 6) {
            ForEach(0..<stepCount, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(index < stepIndex ? Color.accentColor : Color.accentColor.opacity(0.16))
                    .frame(height: 6)
            }
        }
    }
}
