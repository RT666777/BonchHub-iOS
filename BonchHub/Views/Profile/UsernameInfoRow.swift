import SwiftUI
import UIKit

struct UsernameInfoRow: View {
    let username: String
    let displayName: String
    let avatarURL: String?
    let onCopied: (ToastMessage) -> Void
    var onEdit: (() -> Void)? = nil

    @State private var isCodePresented = false

    private var display: String { Username.display(username) }
    private var link: String { Username.link(for: username) }

    var body: some View {
        ZStack(alignment: .trailing) {
            ShareLink(item: link) {
                ProfileInfoRow(title: "Имя пользователя") {
                    Text(display)
                        .font(ProfileInfoMetrics.valueFont)
                        .foregroundStyle(Color.accentColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.trailing, Self.codeButtonSide)
            }
            .buttonStyle(ProfileInfoRowButtonStyle())
            .accessibilityLabel("Имя пользователя \(display)")
            .accessibilityHint("Поделиться ссылкой на профиль")

            codeButton
        }
        .contextMenu { menu }
        .sheet(isPresented: $isCodePresented) {
            UsernameQRCodeSheet(
                username: username,
                displayName: displayName,
                avatarURL: avatarURL
            )
        }
    }

    private var codeButton: some View {
        Button {
            HapticManager.shared.impact(.light)
            isCodePresented = true
        } label: {
            Image(systemName: "qrcode")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .frame(width: Self.codeButtonSide, height: Self.codeButtonSide)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, ProfileInfoMetrics.sideInset - 8)
        .accessibilityLabel("QR-код профиля")
    }

    @ViewBuilder
    private var menu: some View {
        Button {
            copy(display, message: "Имя пользователя скопировано")
        } label: {
            Label("Скопировать имя", systemImage: "doc.on.doc")
        }

        Button {
            copy(link, message: "Ссылка скопирована")
        } label: {
            Label("Скопировать ссылку", systemImage: "link")
        }

        ShareLink(item: link) {
            Label("Поделиться", systemImage: "square.and.arrow.up")
        }

        Button {
            isCodePresented = true
        } label: {
            Label("QR-код", systemImage: "qrcode")
        }

        if let onEdit {
            Section {
                Button(action: onEdit) {
                    Label("Изменить", systemImage: "pencil")
                }
            }
        }
    }

    private func copy(_ value: String, message: String) {
        UIPasteboard.general.string = value
        HapticManager.shared.notification(.success)
        onCopied(ToastMessage(message))
    }

    private static let codeButtonSide: CGFloat = 44
}
