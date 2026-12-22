import SwiftUI

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var systemImage: String = "checkmark.circle.fill"

    init(_ text: String, systemImage: String = "checkmark.circle.fill") {
        self.text = text
        self.systemImage = systemImage
    }
}

extension View {
    func toast(_ message: Binding<ToastMessage?>) -> some View {
        modifier(ToastOverlayModifier(message: message))
    }
}

private struct ToastOverlayModifier: ViewModifier {
    @Binding var message: ToastMessage?

    private static let duration: Duration = .seconds(2)

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    ToastView(message: message)
                        .padding(.bottom, 16)
                        .transition(
                            .move(edge: .bottom).combined(with: .opacity)
                        )
                        .task(id: message.id) {
                            try? await Task.sleep(for: Self.duration)
                            guard !Task.isCancelled else { return }
                            withAnimation(.easeOut(duration: 0.2)) {
                                self.message = nil
                            }
                        }
                }
            }
            .animation(.snappy(duration: 0.28), value: message)
    }
}

private struct ToastView: View {
    let message: ToastMessage

    var body: some View {
        Label(message.text, systemImage: message.systemImage)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                AccessibilityNotification.Announcement(message.text).post()
            }
    }
}
