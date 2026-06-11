import SwiftUI

struct PlaceholderHomeScreenView: View {
    var body: some View {
        ZStack {
            wallpaper

            VStack(spacing: 0) {
                statusBar

                Spacer(minLength: 18)

                appGrid

                Spacer(minLength: 16)

                dock
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.92, green: 0.95, blue: 1.0),
                    Color(red: 0.82, green: 0.90, blue: 0.98),
                    Color(red: 0.76, green: 0.84, blue: 0.95)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color.white.opacity(0.22))
                .frame(width: 220, height: 220)
                .blur(radius: 28)
                .offset(x: -84, y: -250)

            Circle()
                .fill(Color.accentColor.opacity(0.12))
                .frame(width: 280, height: 280)
                .blur(radius: 34)
                .offset(x: 96, y: 180)
        }
    }

    private var statusBar: some View {
        HStack {
            Text("9:41")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.8))

            Spacer()

            HStack(spacing: 4) {
                Circle().frame(width: 4, height: 4)
                Circle().frame(width: 4, height: 4)
                Circle().frame(width: 4, height: 4)
            }
            .foregroundStyle(.primary.opacity(0.55))
        }
        .font(.caption2)
    }

    private var appGrid: some View {
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                PlaceholderAppIcon(title: "Phone", systemImage: "phone.fill", colors: [.green, .mint])
                PlaceholderAppIcon(title: "Messages", systemImage: "message.fill", colors: [.green, .teal])
                PlaceholderAppIcon(title: "Safari", systemImage: "safari.fill", colors: [.blue, .cyan])
            }

            HStack(spacing: 16) {
                PlaceholderAppIcon(title: "Photos", systemImage: "photo.fill.on.rectangle.fill", colors: [.pink, .orange])
                PlaceholderAppIcon(title: "Settings", systemImage: "gearshape.fill", colors: [.gray, .blue])
                PlaceholderAppIcon(title: "Mail", systemImage: "envelope.fill", colors: [.indigo, .blue])
            }
        }
    }

    private var dock: some View {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill(Color.white.opacity(0.28))
            .overlay {
                HStack(spacing: 20) {
                    DockIcon(systemImage: "phone.fill", colors: [.green, .mint])
                    DockIcon(systemImage: "message.fill", colors: [.green, .teal])
                    DockIcon(systemImage: "safari.fill", colors: [.blue, .cyan])
                    DockIcon(systemImage: "music.note", colors: [.pink, .purple])
                }
            }
            .frame(height: 92)
    }
}

private struct PlaceholderAppIcon: View {
    let title: String
    let systemImage: String
    let colors: [Color]

    var body: some View {
        VStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    Image(systemName: systemImage)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 74, height: 74)
                .shadow(color: .black.opacity(0.12), radius: 10, x: 0, y: 8)

            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.8))
        }
    }
}

private struct DockIcon: View {
    let systemImage: String
    let colors: [Color]

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(
                LinearGradient(
                    colors: colors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 54, height: 54)
            .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 6)
    }
}
