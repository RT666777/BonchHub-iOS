import SwiftUI

enum OnboardingProfileField: Hashable {
    case firstName
    case lastName
    case username
}

struct OnboardingProfileSetupForm: View {
    @Bindable var model: OnboardingProfileSetupModel
    var focus: FocusState<OnboardingProfileField?>.Binding
    var tint: Color = .blue

    private static let rowHeight: CGFloat = 50
    private static let cornerRadius: CGFloat = 24
    private static let iconColumn: CGFloat = 28 + 12

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            card
            statusLine
                .padding(.horizontal, 16)
        }
        .disabled(model.phase == .saving)
    }

    private var card: some View {
        VStack(spacing: 0) {
            nameRow
            separator
            visibilityRow

            if model.isPublic {
                separator
                usernameRow
                    .transition(.onboardingBlurFade.combined(with: .move(edge: .top)))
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

    private var nameRow: some View {
        row(icon: "person.fill", color: .orange) {
            HStack(spacing: 12) {
                TextField("Имя", text: $model.firstName)
                    .textContentType(.givenName)
                    .focused(focus, equals: .firstName)
                    .submitLabel(.next)
                    .onSubmit { focus.wrappedValue = .lastName }

                Rectangle()
                    .fill(.white.opacity(0.12))
                    .frame(width: 0.5, height: 24)

                TextField("Фамилия", text: $model.lastName)
                    .textContentType(.familyName)
                    .focused(focus, equals: .lastName)
                    .submitLabel(model.isPublic ? .next : .done)
                    .onSubmit { focus.wrappedValue = model.isPublic ? .username : nil }
            }
            .autocorrectionDisabled()
        }
    }

    private var visibilityRow: some View {
        row(
            icon: model.isPublic ? "globe" : "lock.fill",
            color: model.isPublic ? .blue : .gray
        ) {
            Toggle("Публичный профиль", isOn: isPublicBinding)
                .tint(tint)
        }
    }

    private var usernameRow: some View {
        row(icon: "at", color: .purple) {
            HStack(spacing: 2) {
                Text("@")
                    .foregroundStyle(.secondary)
                TextField("имя_пользователя", text: $model.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .keyboardType(.asciiCapable)
                    .focused(focus, equals: .username)
                    .submitLabel(.done)
                    .onSubmit { focus.wrappedValue = nil }
                    .accessibilityLabel("Имя пользователя")

                usernameBadge
                    .padding(.leading, 8)
            }
        }
    }

    @ViewBuilder
    private var usernameBadge: some View {
        Group {
            switch model.usernameChecker.state {
            case .checking:
                ProgressView()
                    .controlSize(.small)
            case .available:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .own:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
            case .taken, .invalid:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
            case .idle:
                EmptyView()
            }
        }
        .font(.system(size: 18))
        .frame(width: 22, height: 22)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        .animation(.snappy(duration: 0.25), value: model.usernameChecker.state)
        .accessibilityHidden(true)
    }

    private func row<Content: View>(
        icon: String,
        color: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 12) {
            TGIconBox(icon: icon, color: color)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, 14)
        .frame(height: Self.rowHeight)
    }

    private var isPublicBinding: Binding<Bool> {
        Binding(
            get: { model.isPublic },
            set: { newValue in
                HapticManager.shared.selection()
                if !newValue, focus.wrappedValue == .username {
                    focus.wrappedValue = nil
                }
                withAnimation(.smooth(duration: 0.4)) {
                    model.isPublic = newValue
                }
            }
        )
    }

    private var statusLine: some View {
        let status = self.status
        return ZStack(alignment: .topLeading) {
            Text(status.text)
                .font(.footnote)
                .foregroundStyle(status.color)
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(status.text)
                .transition(.onboardingBlurFade)
        }
        .animation(.smooth(duration: 0.3), value: status.text)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private struct Status {
        let text: String
        let color: Color
    }

    private var status: Status {
        if case let .failed(message) = model.phase {
            return Status(text: message, color: .red)
        }
        if let problem = model.nameProblem {
            return Status(text: problem, color: .orange)
        }
        guard model.isPublic else {
            return Status(text: "Профиль скрыт: его видят только собеседники, в поиске его нет.", color: .secondary)
        }
        switch model.usernameChecker.state {
        case let .invalid(message):
            return Status(text: message, color: .red)
        case .checking:
            return Status(text: "Проверяем…", color: .secondary)
        case let .available(name):
            return Status(text: "Имя \(Username.display(name)) свободно.", color: .green)
        case let .taken(name):
            return Status(text: "Имя \(Username.display(name)) уже занято.", color: .red)
        case .own:
            return Status(text: "Это ваше имя пользователя — по нему вас найдут и откроют по ссылке.", color: .secondary)
        case .idle where model.opensProfile:
            return Status(text: "Профиль откроется: вас найдут в поиске. Не хотите — выключите переключатель.", color: .secondary)
        case .idle:
            return Status(text: "Латинские буквы, цифры и подчёркивание. По имени вас найдут и откроют по ссылке.", color: .secondary)
        }
    }
}

private struct OnboardingBlurFadeModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .blur(radius: isActive ? 16 : 0)
            .opacity(isActive ? 0 : 1)
    }
}

extension AnyTransition {
    static var onboardingBlurFade: AnyTransition {
        .modifier(
            active: OnboardingBlurFadeModifier(isActive: true),
            identity: OnboardingBlurFadeModifier(isActive: false)
        )
    }
}
