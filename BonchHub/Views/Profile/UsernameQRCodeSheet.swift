import SwiftUI
import UIKit

struct UsernameQRCodeSheet: View {
    let username: String
    let displayName: String
    let avatarURL: String?

    @Environment(\.dismiss) private var dismiss

    private var link: String { Username.link(for: username) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 0)

                UsernameQRCodeCard(
                    username: username,
                    displayName: displayName,
                    avatarURL: avatarURL
                )
                .padding(.horizontal, 24)

                Text("Наведите камеру на код — откроется профиль в приложении.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Spacer(minLength: 0)

                shareButton
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("QR-код")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.close) { dismiss() }
            }
        }
    }

    @ViewBuilder
    private var shareButton: some View {
        let label = Text("Поделиться ссылкой")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)

        Group {
            if #available(iOS 26.0, *) {
                ShareLink(item: link) { label }
                    .buttonStyle(.glassProminent)
            } else {
                ShareLink(item: link) { label }
                    .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}

struct UsernameQRCodeCard: View {
    let username: String
    let displayName: String
    let avatarURL: String?

    @Environment(\.displayScale) private var displayScale

    @State private var rendered: RenderedCode?

    var body: some View {
        VStack(spacing: 20) {
            code

            VStack(spacing: 4) {
                Text(Username.display(username))
                    .font(.title3.weight(.semibold))
                Text(displayName)
                    .font(.subheadline)
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
        }
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .task(id: TaskKey(username: username, scale: displayScale)) {
            await renderCode()
        }
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color.accentColor,
                Color.accentColor.mix(with: .black, by: 0.22)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var code: some View {
        ZStack {
            if let rendered {
                Image(decorative: rendered.image, scale: displayScale)
                    .interpolation(.none)

                AvatarView(url: avatarURL, name: displayName, size: rendered.avatarSide)
                    .overlay(
                        Circle().strokeBorder(.white, lineWidth: 3)
                    )
            } else {
                Color.clear
            }
        }
        .frame(width: Self.codeSide, height: Self.codeSide)
    }

    private struct TaskKey: Equatable {
        let username: String
        let scale: CGFloat
    }

    private struct RenderedCode {
        let image: CGImage
        let avatarSide: CGFloat
    }

    private func renderCode() async {
        let link = Username.link(for: username)
        let scale = displayScale
        let side = Self.codeSide

        let result = await Task.detached(priority: .userInitiated) { () -> RenderedCode? in
            guard let matrix = QRCode.matrix(for: link),
                  let image = QRCode.image(
                      matrix: matrix,
                      side: side,
                      scale: scale,
                      color: CGColor(gray: 1, alpha: 1),
                      hasCutout: true
                  )
            else { return nil }

            return RenderedCode(
                image: image,
                avatarSide: QRCode.cutout(matrixSize: matrix.size, side: side).rect.width
            )
        }.value

        guard !Task.isCancelled, let result else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            rendered = result
        }
    }

    private static let codeSide: CGFloat = 260
}

#Preview {
    UsernameQRCodeSheet(
        username: "artem_v",
        displayName: "Артём Спиридонов",
        avatarURL: nil
    )
}
