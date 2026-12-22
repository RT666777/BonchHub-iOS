import SwiftUI

struct UsernameEditorView: View {
    @ObservedObject var viewModel: ProfileViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var checker = UsernameAvailabilityChecker()
    @State private var isSaving = false
    @State private var isRemoving = false
    @State private var saveError: String?
    @State private var isPublicProfileOfferPresented = false
    @State private var didLoadInitialValue = false

    var body: some View {
        Form {
            if !viewModel.isPublicProfile {
                privateProfileSection
            }

            Section {
                HStack(spacing: 2) {
                    Text("@")
                        .foregroundStyle(.secondary)
                    TextField("имя_пользователя", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                        .keyboardType(.asciiCapable)
                        .submitLabel(.done)
                        .onSubmit { save() }
                        .onChange(of: text) { _, newValue in
                            handleTextChange(newValue)
                        }
                }
            } header: {
                Text("Имя пользователя")
            } footer: {
                footer
            }

            if currentUsername != nil {
                Section {
                    Button(role: .destructive) {
                        removeUsername()
                    } label: {
                        HStack {
                            Text("Удалить имя пользователя")
                            if isRemoving {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isBusy)
                } footer: {
                    Text("Без имени пользователя профиль останется доступен по поиску и по переписке — исчезнет только ссылка на него.")
                }
            }
        }
        .navigationTitle("Имя пользователя")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            SaveToolbarItem(isDisabled: !canSave, isInProgress: isSaving) { save() }
        }
        .alert("Сделать профиль публичным?", isPresented: $isPublicProfileOfferPresented) {
            Button("Сделать публичным") { save(enablingPublicProfile: true) }
                .keyboardShortcut(.defaultAction)
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Имя пользователя есть только у публичного профиля. Профиль станет виден в поиске, и его можно будет открыть по ссылке.")
        }
        .alert("Не удалось сохранить", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK") { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
        .onAppear {
            guard !didLoadInitialValue else { return }
            didLoadInitialValue = true
            text = currentUsername ?? ""
        }
        .onDisappear { checker.cancel() }
    }

    private var privateProfileSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                TGIconBox(icon: "lock.fill", color: .gray)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Профиль скрыт")
                    Text("Имя пользователя есть только у публичного профиля: по нему вас находят в поиске и открывают по ссылке.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            Button {
                enablePublicProfile()
            } label: {
                HStack {
                    Text("Сделать профиль публичным")
                    if viewModel.isUpdatingPublicProfile, !isSaving {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(isBusy)
        }
    }

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusLine

            Text("Латинские буквы, цифры и подчёркивание, от \(Username.minLength) до \(Username.maxLength) символов. Начинается с буквы.")

            if let link = shareableLink {
                Text("Ссылка на профиль: \(link)")
                    .textSelection(.enabled)
            }
        }
        .font(.caption)
    }

    @ViewBuilder
    private var statusLine: some View {
        switch checker.state {
        case .idle:
            EmptyView()
        case let .invalid(message):
            Text(message).foregroundStyle(.red)
        case .checking:
            Text("Проверяем…").foregroundStyle(.secondary)
        case let .available(name):
            Text("Имя \(Username.display(name)) свободно.").foregroundStyle(.green)
        case let .taken(name):
            Text("Имя \(Username.display(name)) уже занято.").foregroundStyle(.red)
        case .own:
            Text("Это ваше имя пользователя.").foregroundStyle(.secondary)
        }
    }

    private var shareableLink: String? {
        guard let currentUsername,
              Username.normalized(text).lowercased() == currentUsername.lowercased() else {
            return nil
        }
        return Username.link(for: currentUsername)
    }

    private var currentUsername: String? {
        viewModel.username?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
    }

    private var isBusy: Bool { isSaving || isRemoving || viewModel.isUpdatingPublicProfile }

    private var canSave: Bool {
        let value = Username.normalized(text)
        guard !isBusy, Username.validate(value) == nil else { return false }
        if let currentUsername, currentUsername == value { return false }
        return !checker.blocksSaving
    }

    private func handleTextChange(_ newValue: String) {
        let filtered = Username.filtered(newValue)
        if filtered != newValue {
            text = filtered
            return
        }

        saveError = nil
        checker.check(filtered, current: currentUsername)
    }

    private func save(enablingPublicProfile: Bool = false) {
        guard canSave else { return }
        guard enablingPublicProfile || viewModel.isPublicProfile else {
            isPublicProfileOfferPresented = true
            return
        }
        let value = Username.normalized(text)

        checker.cancel()
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                if enablingPublicProfile {
                    try await viewModel.setPublicProfile(true)
                }
                try await viewModel.saveUsername(value)
                HapticManager.shared.notification(.success)
                dismiss()
            } catch let error as UsernameUpdateError {
                HapticManager.shared.notification(.error)
                switch error {
                case .taken:
                    checker.settle(.taken(value))
                case let .invalidFormat(message):
                    checker.settle(.invalid(message))
                case .profilePrivate:
                    viewModel.noteProfileIsPrivate()
                    isPublicProfileOfferPresented = true
                default:
                    saveError = error.errorDescription
                }
            } catch where error.isShownAsRateLimitAlert {
                HapticManager.shared.notification(.error)
            } catch where !error.isCancellation {
                HapticManager.shared.notification(.error)
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            } catch {}
        }
    }

    private func enablePublicProfile() {
        Task {
            do {
                try await viewModel.setPublicProfile(true)
                HapticManager.shared.notification(.success)
            } catch where !error.isCancellation {
                HapticManager.shared.notification(.error)
                guard !error.isShownAsRateLimitAlert else { return }
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            } catch {}
        }
    }

    private func removeUsername() {
        checker.cancel()
        isRemoving = true
        Task {
            defer { isRemoving = false }
            do {
                try await viewModel.removeUsername()
                HapticManager.shared.notification(.success)
                text = ""
                checker.settle(.idle)
            } catch where !error.isCancellation {
                HapticManager.shared.notification(.error)
                guard !error.isShownAsRateLimitAlert else { return }
                saveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            } catch {}
        }
    }
}

private extension String {
    var nilIfBlank: String? { isEmpty ? nil : self }
}
