import SwiftUI

struct DatingSettingsView: View {
    @State private var store = DatingStore.shared
    @State private var isEditorPresented = false
    @State private var isPreviewPresented = false
    @State private var showsDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var pendingVisible: Bool?
    @State private var pendingHidesFromClassmates: Bool?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let own = store.own {
                Section {
                    header(own)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section {
                    Button {
                        isEditorPresented = true
                    } label: {
                        Label {
                            Text("Редактировать анкету").foregroundStyle(Color.primary)
                        } icon: {
                            Image(systemName: "pencil")
                        }
                    }
                    Button {
                        isPreviewPresented = true
                    } label: {
                        Label {
                            Text("Как меня видят").foregroundStyle(Color.primary)
                        } icon: {
                            Image(systemName: "eye")
                        }
                    }
                }

                Section {
                    Toggle(isOn: visibleBinding(own)) {
                        Label("Показывать мою анкету", systemImage: "person.crop.rectangle")
                    }
                    .disabled(isHiddenByModeration(own))
                } footer: {
                    Text("Выключите, чтобы взять паузу: анкета пропадёт из чужих лент. Лайки и чаты останутся.")
                }

                Section {
                    Toggle(isOn: classmatesBinding(own)) {
                        Label("Не показывать одногруппникам", systemImage: "person.2.slash")
                    }
                } footer: {
                    Text("Одногруппники не увидят вашу анкету, а вы — их.")
                }

                Section {
                    NavigationLink {
                        DatingBlockedView()
                    } label: {
                        Label("Заблокированные", systemImage: "hand.raised")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        showsDeleteConfirmation = true
                    } label: {
                        Label("Удалить анкету", systemImage: "trash")
                    }
                    .disabled(isDeleting)
                    .confirmationDialog("Удалить анкету?", isPresented: $showsDeleteConfirmation, titleVisibility: .visible) {
                        Button("Удалить анкету", role: .destructive) {
                            Task {
                                isDeleting = true
                                await store.deleteProfile()
                                isDeleting = false
                                dismiss()
                            }
                        }
                    } message: {
                        Text("Анкету, фото и лайки вернуть не получится. Чаты останутся.")
                    }
                } footer: {
                    Text("Анкета, её фото и лайки удалятся. Переписки в «Сообщениях» останутся.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Моя анкета")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarAlongsideTransition()
        .tint(.datingAccent)
        .toast($store.toast)
        .sheet(isPresented: $isEditorPresented) {
            if let own = store.own {
                DatingEditorView(initial: own.content)
            }
        }
        .sheet(isPresented: $isPreviewPresented) {
            NavigationStack {
                ScrollView {
                    if let preview = store.ownPreview {
                        DatingProfileCard(profile: preview)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 16)
                    }
                }
                .winterBackground()
                .navigationTitle("Как меня видят")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        DatingCloseButton { isPreviewPresented = false }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func header(_ own: DatingOwnProfile) -> some View {
        if case let .hiddenByModeration(reason) = own.status {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "eye.slash.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Анкета скрыта модерацией").font(.headline)
                    Text(reason).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: DatingMetrics.innerRadius))
        } else {
            HStack(spacing: 16) {
                Color.clear
                    .frame(width: 84, height: 105)
                    .overlay { DatingPhotoView(photo: own.content.photos.first) }
                    .clipShape(.rect(cornerRadius: DatingMetrics.innerRadius))
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.ownPreview.map { "\($0.firstName), \($0.age)" } ?? own.firstName)
                        .font(.title2.bold())
                    Text(own.content.modes.map(\.title).joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    statusLabel(own.status)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private func statusLabel(_ status: DatingProfileStatus) -> some View {
        let isActive = status == .active
        return HStack(spacing: 5) {
            Image(systemName: isActive ? "checkmark.circle.fill" : "pause.circle.fill")
                .contentTransition(.symbolEffect(.replace))
            Text(isActive ? "Анкета видна" : "На паузе")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(isActive ? .green : .orange)
    }

    private func isHiddenByModeration(_ own: DatingOwnProfile) -> Bool {
        if case .hiddenByModeration = own.status { return true }
        return false
    }

    private func visibleBinding(_ own: DatingOwnProfile) -> Binding<Bool> {
        Binding(
            get: { pendingVisible ?? (store.own?.status == .active) },
            set: { visible in
                pendingVisible = visible
                Task {
                    await store.setPaused(!visible)
                    pendingVisible = nil
                }
            }
        )
    }

    private func classmatesBinding(_ own: DatingOwnProfile) -> Binding<Bool> {
        Binding(
            get: { pendingHidesFromClassmates ?? (store.own?.content.hidesFromClassmates ?? false) },
            set: { hides in
                guard var draft = store.own?.content else { return }
                draft.hidesFromClassmates = hides
                pendingHidesFromClassmates = hides
                Task {
                    do {
                        try await store.update(draft)
                    } catch {
                        store.toast = ToastMessage(
                            DatingStore.message(for: error),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                    }
                    pendingHidesFromClassmates = nil
                }
            }
        )
    }
}

struct DatingBlockedView: View {
    @State private var store = DatingStore.shared

    var body: some View {
        Group {
            switch store.blockedState {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .failed(message):
                ContentUnavailableView("Не загрузилось", systemImage: "wifi.exclamationmark", description: Text(message))
            case .loaded:
                if store.blockedProfiles.isEmpty {
                    ContentUnavailableView(
                        "Никого нет",
                        systemImage: "hand.raised",
                        description: Text("Здесь будут те, кого вы заблокировали в знакомствах.")
                    )
                } else {
                    List(store.blockedProfiles) { profile in
                        HStack(spacing: 12) {
                            Color.clear
                                .frame(width: 44, height: 55)
                                .overlay { DatingPhotoView(photo: profile.mainPhoto) }
                                .clipShape(.rect(cornerRadius: 10))
                            Text("\(profile.firstName), \(profile.age)")
                            Spacer()
                            Button("Разблокировать") {
                                Task { await store.unblock(profile) }
                            }
                            .datingGlassButtonStyle()
                            .controlSize(.small)
                        }
                    }
                    .animation(.smooth, value: store.blockedProfiles.map(\.id))
                }
            }
        }
        .navigationTitle("Заблокированные")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarAlongsideTransition()
        .tint(.datingAccent)
        .task { await store.loadBlocked() }
    }
}
