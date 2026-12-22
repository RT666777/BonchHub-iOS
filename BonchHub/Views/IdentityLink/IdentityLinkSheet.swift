import Combine
import SwiftUI
import UIKit

struct IdentityLinkPrompt: Identifiable, Equatable {
    let id: String
}

struct IdentityLinkSheet: View {
    @StateObject private var model: IdentityLinkViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(code: String) {
        _model = StateObject(wrappedValue: IdentityLinkViewModel(code: code))
    }

    init(model: IdentityLinkViewModel) {
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        NavigationStack {
            stateBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemGroupedBackground))
                .bottomActionBar { actions }
                .navigationTitle("Подтверждение")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    DismissToolbarItem(.close, isDisabled: model.isSubmitting) { close() }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled(model.isSubmitting)
        .task { await model.load() }
    }

    private var stateBody: some View {
        ZStack {
            switch model.state {
            case .loading:
                ProgressView()
                    .controlSize(.large)
                    .transition(.opacity)
            case let .ready(request):
                consent(for: request)
                    .transition(.blurReplace)
            case let .approved(request):
                approved(request)
                    .transition(.blurReplace)
            case let .failed(error):
                failure(error)
                    .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.3), value: model.state)
    }

    private func consent(for request: IdentityLinkRequest) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                header(
                    title: request.clientTitle,
                    subtitle: request.isRelink
                        ? "Подтвердите привязку заново"
                        : "Приложение просит подтвердить, что вы студент СПбГУТ"
                )
                .padding(.bottom, 4)

                field(
                    caption: "Что увидит приложение",
                    footnote: "«\(request.clientTitle)» получит \(request.scopeSummary). Логин и пароль личного кабинета не передаются."
                ) {
                    row(
                        icon: "person.text.rectangle",
                        title: request.student.displayName.isEmpty
                            ? "Имя и фамилия из профиля"
                            : request.student.displayName
                    )
                    if let group = request.student.groupName, !group.isEmpty {
                        rowDivider
                        row(icon: "person.3", title: group)
                    }
                }

                if let label = request.subjectLabel {
                    field(
                        caption: "Аккаунт в Telegram",
                        footnote: "Подтверждение получит именно этот аккаунт. Если он не ваш — закройте окно."
                    ) {
                        row(icon: "paperplane", title: label)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
    }

    private func approved(_ request: IdentityLinkRequest) -> some View {
        IdentityLinkOutcome(
            symbol: "checkmark.circle.fill",
            tint: .green,
            title: "Статус подтверждён",
            message: "Можно возвращаться в «\(request.clientTitle)»."
        )
    }

    private func failure(_ error: IdentityLinkError) -> some View {
        IdentityLinkOutcome(
            symbol: symbol(for: error),
            tint: .secondary,
            title: title(for: error),
            message: error.errorDescription ?? "Не удалось подтвердить"
        )
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            switch model.state {
            case .loading:
                EmptyView()

            case .ready:
                ActionButton(kind: .prominent, isDisabled: model.isSubmitting) {
                    Task { await model.approve() }
                } label: {
                    HStack(spacing: 8) {
                        if model.isSubmitting {
                            ProgressView().controlSize(.small)
                        }
                        Text(model.isSubmitting ? "Подтверждаем…" : "Подтвердить")
                    }
                }

                ActionButton(kind: .secondary, isDisabled: model.isSubmitting) {
                    close()
                } label: {
                    Text("Не сейчас")
                }

            case let .approved(request):
                if let returnURL = request.returnURL.flatMap(URL.init(string:)) {
                    ActionButton(kind: .prominent) {
                        openURL(returnURL)
                        dismiss()
                    } label: {
                        Text("Вернуться в Telegram")
                    }
                } else {
                    ActionButton(kind: .prominent) { dismiss() } label: {
                        Text("Готово")
                    }
                }

            case let .failed(error):
                if case .unavailable = error {
                    ActionButton(kind: .prominent) {
                        Task { await model.load() }
                    } label: {
                        Text("Повторить")
                    }

                    ActionButton(kind: .secondary) { dismiss() } label: {
                        Text("Закрыть")
                    }
                } else {
                    ActionButton(kind: .prominent) { dismiss() } label: {
                        Text("Закрыть")
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .animation(.smooth(duration: 0.3), value: model.state)
    }

    private func header(title: String, subtitle: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(
                    Color.accentColor.gradient,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )

            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 12)
    }

    private func field<Content: View>(
        caption: String,
        footnote: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )

            Text(footnote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        }
    }

    private func row(icon: String, title: String) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 52)
    }

    private func symbol(for error: IdentityLinkError) -> String {
        switch error {
        case .cabinetNotLinked: "person.crop.circle.badge.exclamationmark"
        case .requestExpired: "clock.badge.exclamationmark"
        case .alreadyLinked: "link.badge.plus"
        case .notSignedIn: "person.crop.circle.badge.questionmark"
        case .refused, .unavailable: "exclamationmark.triangle"
        }
    }

    private func title(for error: IdentityLinkError) -> String {
        switch error {
        case .cabinetNotLinked: "Кабинет не привязан"
        case .requestExpired: "Запрос устарел"
        case .alreadyLinked: "Привязка занята"
        case .notSignedIn: "Нужен вход"
        case .refused, .unavailable: "Не удалось подтвердить"
        }
    }

    private func close() {
        model.declineIfPending()
        dismiss()
    }
}

private struct IdentityLinkOutcome: View {
    let symbol: String
    let tint: Color
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 60))
                .foregroundStyle(tint)
                .modifier(DrawnOnAppearance())

            Text(title)
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
    }
}

private struct DrawnOnAppearance: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.transition(.symbolEffect(.drawOn))
        } else {
            content.transition(.scale(scale: 0.8).combined(with: .opacity))
        }
    }
}

private enum ActionButtonKind {
    case prominent
    case secondary
}

private struct ActionButton<Label: View>: View {
    let kind: ActionButtonKind
    var isDisabled: Bool = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .modifier(ActionButtonStyle(kind: kind))
        .controlSize(.large)
        .disabled(isDisabled)
    }
}

private struct ActionButtonStyle: ViewModifier {
    let kind: ActionButtonKind

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            switch kind {
            case .prominent: content.buttonStyle(.glassProminent)
            case .secondary: content.buttonStyle(.glass)
            }
        } else {
            switch kind {
            case .prominent: content.buttonStyle(.borderedProminent)
            case .secondary: content.buttonStyle(.bordered)
            }
        }
    }
}

private extension View {
    func bottomActionBar(@ViewBuilder content: @escaping () -> some View) -> some View {
        modifier(BottomActionBar(bar: content))
    }
}

private struct BottomActionBar<Bar: View>: ViewModifier {
    @ViewBuilder let bar: () -> Bar

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.safeAreaBar(edge: .bottom) { bar() }
        } else {
            content.safeAreaInset(edge: .bottom) {
                bar()
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .background(.bar)
            }
        }
    }
}

@MainActor
final class IdentityLinkViewModel: ObservableObject {
    enum State: Equatable {
        case loading
        case ready(IdentityLinkRequest)
        case approved(IdentityLinkRequest)
        case failed(IdentityLinkError)
    }

    @Published private(set) var state: State = .loading
    @Published private(set) var isSubmitting = false

    private let code: String
    private let service: any IdentityLinkRequesting

    init(code: String, service: (any IdentityLinkRequesting)? = nil) {
        self.code = code
        self.service = service ?? IdentityLinkService()
    }

    func load() async {
        state = .loading
        do {
            state = .ready(try await service.request(code: code))
        } catch {
            state = .failed(IdentityLinkService.mapped(error))
        }
    }

    func approve() async {
        guard case .ready = state, !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let request = try await service.approve(code: code)
            HapticManager.shared.notification(.success)
            state = .approved(request)
        } catch where error.isShownAsRateLimitAlert {
            HapticManager.shared.notification(.error)
        } catch {
            HapticManager.shared.notification(.error)
            state = .failed(IdentityLinkService.mapped(error))
        }
    }

    func declineIfPending() {
        guard case .ready = state else { return }
        let service = service
        let code = code
        Task { await service.decline(code: code) }
    }
}
