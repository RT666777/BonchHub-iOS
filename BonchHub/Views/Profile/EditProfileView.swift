import SwiftUI
import PhotosUI

struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: ProfileViewModel
    
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var description = ""
    @State private var status = ""
    @State private var isLoading = false
    @State private var saveError: String?
    @State private var isConfirmingAvatarDeletion = false
    @State private var avatarDeletionError: String?
    
    private let nameLimit = 30
    private let bioLimit = 70
    private let statusLimit = 30
    
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 16) {
                        avatarView
                        avatarActions
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                
                Section("Личные данные") {
                    nameField("Имя", text: $firstName)
                        .textContentType(.givenName)
                    
                    nameField("Фамилия", text: $lastName)
                        .textContentType(.familyName)
                    
                    HStack {
                        TextField("Статус", text: $status)
                            .onChange(of: status) { _, newValue in
                                if newValue.count > statusLimit {
                                    status = String(newValue.prefix(statusLimit))
                                }
                            }
                        
                        Spacer()
                        
                        Text("\(status.count)/\(statusLimit)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                Section {
                    NavigationLink {
                        UsernameEditorView(viewModel: viewModel)
                    } label: {
                        HStack {
                            Text("Имя пользователя")
                            Spacer(minLength: 8)
                            Text(viewModel.username.map(Username.display) ?? "Не выбрано")
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }

                Section {
                    TextField("Расскажите о себе", text: $description, axis: .vertical)
                        .lineLimit(3...6)
                        .onChange(of: description) { _, newValue in
                            if newValue.count > bioLimit {
                                description = String(newValue.prefix(bioLimit))
                            }
                        }
                } header: {
                    Text("О себе")
                } footer: {
                    Text("\(description.count)/\(bioLimit)")
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .navigationTitle("Редактировать")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Не удалось сохранить", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            ), actions: {
                Button("OK") { saveError = nil }
            }, message: {
                Text(saveError ?? "")
            })
            .alert("Не удалось удалить фото", isPresented: Binding(
                get: { avatarDeletionError != nil },
                set: { if !$0 { avatarDeletionError = nil } }
            ), actions: {
                Button("OK") { avatarDeletionError = nil }
            }, message: {
                Text(avatarDeletionError ?? "")
            })
            .toolbar {
                DismissToolbarItem(.cancel, besidePrimaryAction: true) { dismiss() }

                SaveToolbarItem(
                    isDisabled: firstName.isEmpty || lastName.isEmpty,
                    isInProgress: isLoading,
                    action: save
                )
            }
            .onAppear {
                firstName = viewModel.firstName
                lastName = viewModel.lastName
                description = viewModel.description
                status = viewModel.status
            }
        }
    }
    
    @ViewBuilder
    private var avatarActions: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 12) {
                avatarActionButtons
            }
        } else {
            avatarActionButtons
        }
    }

    private var avatarActionButtons: some View {
        let hasAvatar = viewModel.avatarUrl != nil
        let isUploading = viewModel.isAvatarUploading
        let isBusy = viewModel.isAvatarBusy

        return HStack(spacing: 12) {
            PhotosPicker(selection: $viewModel.selectedAvatarItem, matching: .images) {
                AvatarActionLabel(
                    kind: .change,
                    title: hasAvatar ? "Изменить" : "Выбрать фото",
                    isInProgress: isUploading
                )
            }
            .avatarActionButtonStyle(.change)
            .disabled(isBusy)

            if hasAvatar {
                Button(role: .destructive) {
                    isConfirmingAvatarDeletion = true
                } label: {
                    AvatarActionLabel(
                        kind: .delete,
                        title: "Удалить фото",
                        isInProgress: viewModel.isAvatarDeleting
                    )
                }
                .avatarActionButtonStyle(.delete)
                .disabled(isBusy)
                .confirmationDialog(
                    "Удалить фото профиля?",
                    isPresented: $isConfirmingAvatarDeletion,
                    titleVisibility: .visible
                ) {
                    Button("Удалить фото", role: .destructive) {
                        deleteAvatar()
                    }
                    Button("Отмена", role: .cancel) {}
                }
            }
        }
        .controlSize(.large)
        .animation(.default, value: hasAvatar)
    }

    @ViewBuilder
    private var avatarView: some View {
        if let urlString = viewModel.avatarUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                ProgressView()
            }
            .frame(width: 100, height: 100)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.accentColor.opacity(0.3), lineWidth: 1))
        } else {
            Circle()
                .fill(Color(.systemGray5))
                .frame(width: 100, height: 100)
                .overlay {
                    Image(systemName: "person.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.gray)
                }
        }
    }
    
    private func nameField(_ title: String, text: Binding<String>) -> some View {
        HStack {
            TextField(title, text: text)
                .onChange(of: text.wrappedValue) { _, newValue in
                    if newValue.count > nameLimit {
                        text.wrappedValue = String(newValue.prefix(nameLimit))
                    }
                }
            
            Spacer()
            
            Text("\(text.wrappedValue.count)/\(nameLimit)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
    
    private func deleteAvatar() {
        Task {
            do {
                try await viewModel.deleteAvatar()
            } catch where !error.isCancellation {
                avatarDeletionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            } catch {}
        }
    }

    private func save() {
        isLoading = true
        Task {
            let didSave = await viewModel.updateProfileInfo(
                firstName: firstName,
                lastName: lastName,
                description: description,
                status: status
            )
            isLoading = false
            if didSave {
                dismiss()
            } else {
                saveError = viewModel.profileUpdateError ?? "Сохранение недоступно."
            }
        }
    }
}

private nonisolated enum AvatarActionKind {
    case change
    case delete

    var systemImage: String {
        switch self {
        case .change: return "camera"
        case .delete: return "trash"
        }
    }

    var foreground: Color {
        switch self {
        case .change: return .primary
        case .delete: return .white
        }
    }
}

private nonisolated struct AvatarActionLabel: View {
    let kind: AvatarActionKind
    let title: String
    let isInProgress: Bool

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let foreground = kind.foreground.opacity(isEnabled ? 1 : 0.5)

        Label {
            Text(title)
                .fontWeight(.semibold)
        } icon: {
            if isInProgress {
                ProgressView()
                    .tint(foreground)
            } else {
                Image(systemName: kind.systemImage)
            }
        }
        .avatarActionLabelStyle(kind)
        .foregroundStyle(foreground)
    }
}

private extension View {
    @ViewBuilder
    func avatarActionLabelStyle(_ kind: AvatarActionKind) -> some View {
        switch kind {
        case .change: labelStyle(.titleAndIcon)
        case .delete: labelStyle(.iconOnly)
        }
    }

    @ViewBuilder
    func avatarActionButtonStyle(_ kind: AvatarActionKind) -> some View {
        switch kind {
        case .change:
            if #available(iOS 26.0, *) {
                buttonStyle(.glass)
            } else {
                buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        case .delete:
            if #available(iOS 26.0, *) {
                buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .tint(.red)
            } else {
                buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .tint(.red)
            }
        }
    }
}
