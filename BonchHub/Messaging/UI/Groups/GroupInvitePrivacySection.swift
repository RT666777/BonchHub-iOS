import SwiftUI

struct GroupInvitePrivacySection: View {
    @EnvironmentObject private var store: UserMessagingStore

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didFailToLoad = false

    var body: some View {
        if store.isActive {
            Section {
                if let settings = store.messagingSettings {
                    Picker(selection: binding(current: settings.groupInvites)) {
                        ForEach(UserGroupInvitePolicy.allCases, id: \.self) { policy in
                            Text(policy.title).tag(policy)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            TGIconBox(icon: "person.3.fill", color: .indigo)
                            Text("Добавлять в группы")
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(isSaving)
                    .deepLinkHighlightedRow(.privacyGroupInvites)
                } else if didFailToLoad {
                    Button("Повторить") { Task { await load() } }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            } header: {
                Text("Группы")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Кто может добавить вас в групповой чат. Друзья — те, на кого вы подписаны и кто подписан на вас. Выйти из группы можно всегда.")
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else if didFailToLoad, store.messagingSettings == nil {
                        Text("Не удалось загрузить настройку.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .task {
                guard store.messagingSettings == nil else { return }
                await load()
            }
        }
    }

    private func load() async {
        didFailToLoad = false
        didFailToLoad = !(await store.reloadMessagingSettings())
    }

    private func binding(current: UserGroupInvitePolicy) -> Binding<UserGroupInvitePolicy> {
        Binding(
            get: { store.messagingSettings?.groupInvites ?? current },
            set: { newValue in
                guard newValue != store.messagingSettings?.groupInvites else { return }
                save(newValue)
            }
        )
    }

    private func save(_ policy: UserGroupInvitePolicy) {
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                try await store.setGroupInvitePolicy(policy)
            } catch where !error.isCancellation {
                HapticManager.shared.notification(.error)
                errorMessage = GroupChatErrorText.isOffline(error)
                    ? "Нет сети — настройка не сохранилась."
                    : "Не удалось сохранить настройку. Попробуйте ещё раз."
            } catch {}
        }
    }
}

extension UserGroupInvitePolicy {
    var title: String {
        switch self {
        case .everyone: return "Все"
        case .friends: return "Только друзья"
        case .nobody: return "Никто"
        }
    }
}
