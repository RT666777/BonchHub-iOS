import SwiftUI

struct LKDirectAccessSection: View {
    @ObservedObject private var access = LKAccess.shared
    @State private var isPasswordSheetPresented = false
    @State private var enablesOnSave = false

    var body: some View {
        Section {
            TGToggleRow(
                icon: "iphone.radiowaves.left.and.right",
                color: .teal,
                title: "Запросы к ЛК с телефона",
                isOn: Binding(
                    get: { access.prefersPhone && access.hasCredentials && !access.credentialsRejected },
                    set: { isOn in
                        if isOn, !access.hasCredentials || access.credentialsRejected {
                            enablesOnSave = true
                            isPasswordSheetPresented = true
                        } else {
                            access.prefersPhone = isOn
                        }
                    }
                )
            )
            .deepLinkHighlightedRow(.appLKDirect)
            .onAppear { access.refreshCredentialsState() }
            .sheet(isPresented: $isPasswordSheetPresented) {
                LKDirectPasswordSheet(initialLogin: access.storedLogin ?? "") {
                    if enablesOnSave { access.prefersPhone = true }
                    enablesOnSave = false
                }
            }

            Button {
                enablesOnSave = false
                isPasswordSheetPresented = true
            } label: {
                HStack(spacing: 12) {
                    TGIconBox(icon: "key.fill", color: .gray)
                    Text("Пароль от ЛК")
                        .foregroundStyle(Color.primary)
                    Spacer()
                    Text(passwordStatus.text)
                        .foregroundStyle(passwordStatus.color)
                }
            }

            if access.isServerDegraded, access.hasCredentials, !access.prefersPhone {
                Label("Сервер сейчас не достаёт до ЛК — данные берутся с телефона", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Личный кабинет")
        } footer: {
            Text(footerText)
        }
    }

    private var passwordStatus: (text: String, color: Color) {
        if access.credentialsRejected { return ("Не подходит", .red) }
        if access.hasCredentials { return ("На телефоне", .secondary) }
        return ("Не сохранён", .secondary)
    }

    private var footerText: String {
        var text = "Если сервер приложения не может достучаться до ЛК, телефон обращается к ЛК сам — оценки, письма, файлы группы и отметка на паре продолжают работать. С переключателем телефон всегда спрашивает ЛК первым. Пароль хранится только на этом устройстве."
        if let date = access.lastPhoneSuccess {
            text += " Последний ответ ЛК телефону — \(date.formatted(date: .omitted, time: .shortened))."
        } else if let failure = access.lastPhoneFailure {
            text += " Последняя попытка: \(failure)"
        }
        return text
    }
}

private struct LKDirectPasswordSheet: View {
    let initialLogin: String
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var login = ""
    @State private var password = ""
    @State private var isVerifying = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: Field?

    private enum Field { case login, password }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email (как логин)", text: $login)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .login)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .password }

                    SecureField("Пароль", text: $password)
                        .textContentType(.password)
                        .focused($focusedField, equals: .password)
                        .submitLabel(.done)
                        .onSubmit(save)
                } header: {
                    Text("Данные от личного кабинета")
                } footer: {
                    Text("Телефон войдёт в ЛК, чтобы проверить пароль. Он хранится только на этом устройстве и нужен, чтобы приложение работало, когда сервер не может достучаться до ЛК.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button(action: save) {
                        HStack {
                            if isVerifying {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text("Проверить и сохранить")
                                    .fontWeight(.bold)
                            }
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            .navigationTitle("Пароль от ЛК")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                DismissToolbarItem(.cancel, isDisabled: isVerifying) {
                    dismiss()
                }
            }
            .interactiveDismissDisabled(isVerifying)
            .onAppear {
                login = initialLogin
                focusedField = initialLogin.isEmpty ? .login : .password
            }
        }
    }

    private var canSave: Bool {
        !isVerifying
            && !login.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
    }

    private func save() {
        guard canSave else { return }
        isVerifying = true
        errorMessage = nil
        focusedField = nil
        Task {
            defer { isVerifying = false }
            do {
                try await LKAccess.shared.verifyAndSave(login: login, password: password)
                onSaved()
                dismiss()
            } catch LKDirectError.credentialsRejected {
                errorMessage = "Личный кабинет не принял логин или пароль."
            } catch {
                guard !error.isCancellation else { return }
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
