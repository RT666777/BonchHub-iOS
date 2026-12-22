import SwiftUI

struct ProfileLoginView: View {
    @ObservedObject var viewModel: ProfileViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var login = ""
    @State private var password = ""
    @State private var hasAcceptedTerms = false
    @FocusState private var focus: Field?

    private let transitionDuration: TimeInterval = 0.4

    private enum Field { case login, password }

    private var credentials: LKSignIn {
        let bundle = Bundle.main
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "BonchHub"
        return LKSignIn(login: login, password: password,
                        deviceLabel: LKSignIn.label(displayName: name, model: UIDevice.current.model))
    }

    private var busy: Bool { viewModel.isSigningIn || viewModel.isSigningOut }
    private var ready: Bool { credentials.isValid && hasAcceptedTerms && !busy }

    var body: some View {
        if APIClient.shared.loginOrigin != nil {
            GeometryReader { viewport in
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        fields
                        if let error = viewModel.signInError {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 280)
                                .padding(.top, 8)
                        }
                        agreement
                            .disabled(busy)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                        Spacer(minLength: 16)
                        signInButton
                            .controlSize(.large)
                            .buttonBorderShape(.capsule)
                            .disabled(!ready && !viewModel.isSigningIn)
                            .allowsHitTesting(!busy)
                    }
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                    .frame(maxWidth: 480, minHeight: viewport.size.height)
                    .animation(reduceMotion ? nil : .smooth(duration: transitionDuration),
                               value: viewport.size.height)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity)
                    .background {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { focus = nil }
                            .accessibilityHidden(true)
                    }
                }
                .background {
                    LoginFrameRate(height: viewport.size.height, duration: reduceMotion ? 0 : transitionDuration)
                        .allowsHitTesting(false)
                }
                .scrollBounceBehavior(focus == nil ? .basedOnSize : .always, axes: .vertical)
                .scrollDismissesKeyboard(.immediately)
                .background(Color(uiColor: .systemGroupedBackground))
            }
            .onChange(of: login) { clearError() }
            .onChange(of: password) { clearError() }
        } else {
            ContentUnavailableView {
                Label("Сервер не настроен", systemImage: "network.slash")
            } description: {
                Text("В этой сборке доступен только деморежим.")
            } actions: {
                Button("Продолжить", action: viewModel.enterDemo)
                    .disabled(busy)
            }
        }
    }

    private func clearError() {
        if viewModel.signInError != nil { viewModel.signInError = nil }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "graduationcap.fill")
                .font(.largeTitle)
                .imageScale(.large)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Bonch Hub")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Вход через личный кабинет СПбГУТ")
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.bottom, 24)
        .allowsHitTesting(false)
    }

    private var fields: some View {
        VStack(spacing: 0) {
            TextField("Логин", text: $login)
                .textContentType(.username)
                .focused($focus, equals: .login)
                .submitLabel(.next)
                .onSubmit { focus = .password }
                .padding(.vertical, 12)
            Divider()
            SecureField("Пароль", text: $password)
                .textContentType(.password)
                .focused($focus, equals: .password)
                .submitLabel(.go)
                .onSubmit { submit() }
                .padding(.vertical, 12)
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 16)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .disabled(busy)
    }

    private var agreement: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                termsToggle
                termsLink
            }
            VStack(alignment: .leading, spacing: 0) {
                termsToggle
                termsLink
                    .padding(.leading, 40)
            }
        }
        .padding(.horizontal, 4)
    }

    private var termsToggle: some View {
        Button {
            HapticManager.shared.selection()
            hasAcceptedTerms.toggle()
        } label: {
            HStack(spacing: 0) {
                Image(systemName: hasAcceptedTerms ? "checkmark.circle.fill" : "circle")
                    .font(.body)
                    .foregroundStyle(hasAcceptedTerms ? Color.accentColor : Color.secondary)
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.28, bounce: 0.22),
                               value: hasAcceptedTerms)
                    .frame(width: 44, height: 44)
                Text("Я принимаю")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Согласие с условиями использования")
        .accessibilityValue(hasAcceptedTerms ? "Принято" : "Не принято")
    }

    private var termsLink: some View {
        NavigationLink(destination: TermsOfUseView()) {
            Text("условия использования")
                .font(.subheadline)
                .foregroundStyle(Color.accentColor)
                .padding(.leading, 4)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var signInButton: some View {
        let button = Button(action: submit) {
            Text("Войти")
                .font(.headline)
                .opacity(busy ? 0 : 1)
                .frame(maxWidth: .infinity)
                .overlay {
                    if busy {
                        ProgressView()
                            .controlSize(.small)
                            .tint(viewModel.isSigningIn ? .white : .secondary)
                    }
                }
                .accessibilityLabel(viewModel.isSigningOut ? "Выходим" : viewModel.isSigningIn ? "Входим" : "Войти")
        }
        if #available(iOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    private func submit() {
        guard ready else { return }
        focus = nil
        viewModel.signInWithLK(credentials)
    }
}

private struct LoginFrameRate: UIViewRepresentable {
    let height: CGFloat
    let duration: TimeInterval

    func makeUIView(context: Context) -> Host { Host() }

    func updateUIView(_ view: Host, context: Context) {
        view.resize(to: height, duration: duration)
    }

    final class Host: UIView {
        private var previousHeight: CGFloat?
        private var updates: UIUpdateLink?
        private var endTime: CFTimeInterval = 0

        func resize(to height: CGFloat, duration: TimeInterval) {
            defer { previousHeight = height }
            guard let previousHeight, previousHeight != height, duration > 0,
                  let screen = window?.windowScene?.screen,
                  screen.maximumFramesPerSecond > 60 else { return }
            endTime = CACurrentMediaTime() + duration
            if updates == nil {
                let maximum = Float(screen.maximumFramesPerSecond)
                let link = UIUpdateLink(view: self) { [weak self] link, _ in
                    guard let self, CACurrentMediaTime() < self.endTime else {
                        link.isEnabled = false
                        return
                    }
                }
                link.preferredFrameRateRange = CAFrameRateRange(minimum: maximum, maximum: maximum, preferred: maximum)
                link.requiresContinuousUpdates = true
                updates = link
            }
            updates?.isEnabled = true
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updates?.isEnabled = false
            updates = nil
        }
    }
}
