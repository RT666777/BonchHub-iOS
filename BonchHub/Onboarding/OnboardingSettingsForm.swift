import SwiftUI

struct OnboardingSettingsForm: View {
    @Bindable var model: OnboardingSettingsModel
    var tint: Color = .blue

    private static let rowHeight: CGFloat = 52
    private static let cornerRadius: CGFloat = 24
    private static let iconColumn: CGFloat = 28 + 12

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            card

            if case let .failed(message) = model.phase {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .padding(.horizontal, 16)
                    .transition(.onboardingBlurFade)
            }
        }
        .animation(.smooth(duration: 0.3), value: model.phase)
        .disabled(model.phase == .saving)
    }

    private var card: some View {
        VStack(spacing: 0) {
            if model.offersPublicProfile {
                row(
                    icon: model.opensProfile ? "globe" : "lock.fill",
                    color: model.opensProfile ? .blue : .gray,
                    title: "Публичный профиль",
                    isOn: binding(\.opensProfile)
                )
            }

            if model.offersPublicProfile, model.offersFeedTab {
                separator
            }

            if model.offersFeedTab {
                row(
                    icon: "newspaper.fill",
                    color: model.addsFeedTab ? .orange : .gray,
                    title: "Лента в таб-баре",
                    isOn: binding(\.addsFeedTab)
                )
            }
        }
        .background {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .fill(.white.opacity(0.08))
                .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
    }

    private var separator: some View {
        Rectangle()
            .fill(.white.opacity(0.12))
            .frame(height: 0.5)
            .padding(.leading, 14 + Self.iconColumn)
    }

    private func row(
        icon: String,
        color: Color,
        title: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            TGIconBox(icon: icon, color: color)
                .contentTransition(.symbolEffect(.replace))
                .animation(.smooth(duration: 0.3), value: color)
                .accessibilityHidden(true)

            Toggle(isOn: isOn) {
                Text(title)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .tint(tint)
        }
        .padding(.horizontal, 14)
        .frame(height: Self.rowHeight)
    }

    private func binding(_ keyPath: ReferenceWritableKeyPath<OnboardingSettingsModel, Bool>) -> Binding<Bool> {
        Binding(
            get: { model[keyPath: keyPath] },
            set: { newValue in
                HapticManager.shared.selection()
                withAnimation(.smooth(duration: 0.4)) {
                    model[keyPath: keyPath] = newValue
                }
            }
        )
    }
}
