import SwiftUI
import UIKit
import Combine

@MainActor
final class GroupInfoActions: ObservableObject {
    @Published private(set) var busyMemberIds: Set<String> = []
    @Published private(set) var isTogglingMute = false
    @Published private(set) var isLeaving = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var refreshFailed = false
    @Published var error: GroupChatErrorText?

    let chatId: Int
    private weak var store: UserMessagingStore?
    var onLeft: () -> Void = {}

    init(store: UserMessagingStore, chatId: Int) {
        self.store = store
        self.chatId = chatId
    }

    func refresh() async {
        guard let store, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            try await store.refreshChat(chatId: chatId)
            refreshFailed = false
        } catch where !GroupChatErrorText.isSilent(error) {
            refreshFailed = true
        } catch {}
    }

    func setMuted(_ isMuted: Bool) {
        perform(.mute, track: { self.isTogglingMute = $0 }) {
            try await $0.setChatMuted(isMuted, chatId: self.chatId)
        }
    }

    func remove(_ userId: String) {
        perform(.removeMember, member: userId) {
            try await $0.removeGroupChatMember(chatId: self.chatId, memberUserId: userId)
        }
    }

    func setRole(_ role: UserChatMemberRole, for userId: String) {
        perform(.setRole, member: userId) {
            try await $0.setGroupChatMemberRole(chatId: self.chatId, memberUserId: userId, role: role)
        }
    }

    func leave() {
        perform(.leave, track: { self.isLeaving = $0 }, onSuccess: { self.onLeft() }) {
            try await $0.leaveGroupChat(chatId: self.chatId)
        }
    }

    private func perform(
        _ operation: GroupChatOperation,
        member: String,
        _ action: @escaping (UserMessagingStore) async throws -> Void
    ) {
        perform(operation, track: { isBusy in
            if isBusy { self.busyMemberIds.insert(member) } else { self.busyMemberIds.remove(member) }
        }, action)
    }

    private func perform(
        _ operation: GroupChatOperation,
        track: @escaping (Bool) -> Void,
        onSuccess: @escaping () -> Void = {},
        _ action: @escaping (UserMessagingStore) async throws -> Void
    ) {
        guard let store else { return }
        track(true)
        Task {
            defer { track(false) }
            do {
                try await action(store)
                onSuccess()
            } catch where !GroupChatErrorText.isSilent(error) {
                self.error = GroupChatErrorText.make(for: error, operation: operation)
            } catch {}
        }
    }
}

private struct GroupMemberItem: Identifiable {
    let peer: UserChatPeer
    let role: UserChatMemberRole
    let isMe: Bool
    var id: String { peer.userId }
}

private enum GroupInfoSheet: Identifiable {
    case edit
    case addMembers
    var id: Int { self == .edit ? 0 : 1 }
}

private enum GroupInfoConfirmation: Identifiable {
    case remove(UserChatPeer)
    case transferOwnership(UserChatPeer)

    var id: String {
        switch self {
        case .remove(let peer): return "remove-\(peer.userId)"
        case .transferOwnership(let peer): return "owner-\(peer.userId)"
        }
    }
}

struct GroupInfoView: View {
    @ObservedObject var store: UserMessagingStore
    @ObservedObject var actions: GroupInfoActions
    let onOpenProfile: (UserChatPeer) -> Void
    @ObservedObject private var presence = PresenceStore.shared

    @State private var sheet: GroupInfoSheet?
    @State private var confirmation: GroupInfoConfirmation?
    @State private var isConfirmingLeave = false

    private var chat: UserChat? { store.chat(for: actions.chatId) }
    private var currentUserId: String? { APIClient.shared.authenticatedUserId }

    var body: some View {
        Group {
            if let chat, let group = chat.group {
                content(chat: chat, group: group)
            } else if actions.isRefreshing {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "Группа недоступна",
                    systemImage: "person.3",
                    description: Text("Вы больше не состоите в этой группе.")
                )
            }
        }
        .winterBackground()
        .navigationTitle("Информация")
        .navigationBarTitleDisplayMode(.inline)
        .task { await actions.refresh() }
        .alert(
            actions.error?.title ?? "",
            isPresented: Binding(get: { actions.error != nil }, set: { if !$0 { actions.error = nil } }),
            presenting: actions.error
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.message)
        }
    }

    @ViewBuilder
    private func content(chat: UserChat, group: UserChatGroupInfo) -> some View {
        let role = group.viewerRole
        List {
            header(chat: chat, group: group)

            Section {
                Toggle(isOn: Binding(
                    get: { chat.isMuted },
                    set: { actions.setMuted($0) }
                )) {
                    Label("Без звука", systemImage: "bell.slash")
                }
                .disabled(actions.isTogglingMute)
            }

            Section {
                Button {
                    sheet = .addMembers
                } label: {
                    HStack(spacing: GroupPersonRow<EmptyView>.avatarSpacing) {
                        Image(systemName: "person.badge.plus")
                            .font(.title3)
                            .frame(width: GroupPersonRow<EmptyView>.avatarSize)
                        Text("Добавить участников")
                            .listRowSeparatorStartsHere()
                    }
                }
                .disabled(group.memberCount >= GroupLimits.maxMembers)

                let members = memberItems(chat: chat, group: group)
                if members.isEmpty {
                    HStack {
                        Spacer()
                        if actions.refreshFailed {
                            Text("Не удалось загрузить участников")
                                .foregroundStyle(.secondary)
                        } else {
                            ProgressView()
                        }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(members) { member in
                        memberRow(member, viewerRole: role)
                    }
                }
            } header: {
                Text(GroupPlural.participantsCount(group.memberCount))
            } footer: {
                if group.memberCount >= GroupLimits.maxMembers {
                    Text("В группе максимум участников — \(GroupLimits.maxMembers).")
                }
            }

            Section {
                Button(role: .destructive) {
                    isConfirmingLeave = true
                } label: {
                    HStack {
                        Label("Выйти из группы", systemImage: "rectangle.portrait.and.arrow.right")
                        Spacer()
                        if actions.isLeaving { ProgressView() }
                    }
                }
                .foregroundStyle(.red)
                .disabled(actions.isLeaving)
                .confirmationDialog(
                    leaveTitle(group: group, chat: chat),
                    isPresented: $isConfirmingLeave,
                    titleVisibility: .visible
                ) {
                    Button("Выйти из группы", role: .destructive) { actions.leave() }
                    Button("Отмена", role: .cancel) {}
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
        .refreshable { await actions.refresh() }
        .toolbar {
            if role.canEditInfo {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Изм.") {
                        sheet = .edit
                    }
                    .accessibilityLabel("Изменить группу")
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit:
                GroupEditView(store: store, chatId: actions.chatId, group: group)
            case .addMembers:
                GroupAddMembersView(
                    store: store,
                    chatId: actions.chatId,
                    existingMemberIds: Set(chat.members.map(\.userId))
                )
            }
        }
        .confirmationDialog(
            confirmationTitle(group: group, chat: chat),
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible,
            presenting: confirmation
        ) { confirmation in
            switch confirmation {
            case .remove(let peer):
                Button("Исключить", role: .destructive) { actions.remove(peer.userId) }
            case .transferOwnership(let peer):
                Button("Передать владение", role: .destructive) { actions.setRole(.owner, for: peer.userId) }
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private func header(chat: UserChat, group: UserChatGroupInfo) -> some View {
        Section {
            VStack(spacing: 10) {
                GroupAvatarView(photo: group.avatar, title: group.title, size: 96)
                Text(group.title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(GroupPlural.participantsCount(group.memberCount))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private func memberItems(chat: UserChat, group: UserChatGroupInfo) -> [GroupMemberItem] {
        let items = chat.members.enumerated().map { index, peer in
            (index, GroupMemberItem(
                peer: store.publicProfilesByUserId[peer.userId].map(peer.merging(publicProfile:)) ?? peer,
                role: group.role(of: peer.userId),
                isMe: peer.userId == currentUserId
            ))
        }
        func rank(_ role: UserChatMemberRole) -> Int {
            switch role {
            case .owner: return 0
            case .admin: return 1
            case .member: return 2
            }
        }
        return items
            .sorted { lhs, rhs in
                let (l, r) = (rank(lhs.1.role), rank(rhs.1.role))
                return l != r ? l < r : lhs.0 < rhs.0
            }
            .map(\.1)
    }

    @ViewBuilder
    private func memberRow(_ member: GroupMemberItem, viewerRole: UserChatMemberRole) -> some View {
        let isBusy = actions.busyMemberIds.contains(member.id)
        let menu = memberActions(member, viewerRole: viewerRole)
        Button {
            guard !member.isMe else { return }
            onOpenProfile(member.peer)
        } label: {
            let subtitle = presenceSubtitle(member)
            GroupPersonRow(
                name: member.isMe ? "Вы" : member.peer.displayName,
                avatarURL: member.peer.avatarURL,
                subtitle: subtitle.text,
                subtitleStyle: subtitle.isOnline ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
            ) {
                if isBusy {
                    ProgressView()
                } else if let label = roleLabel(member.role) {
                    Text(label)
                        .font(.subheadline)
                        .foregroundStyle(member.role == .owner ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .onAppear { if !member.isMe { presence.retain(member.id) } }
        .onDisappear { if !member.isMe { presence.release(member.id) } }
        .contextMenu {
            if !menu.isEmpty {
                ForEach(menu) { action in
                    Button(role: action.isDestructive ? .destructive : nil) {
                        action.run()
                    } label: {
                        Label(action.title, systemImage: action.systemImage)
                    }
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let remove = menu.first(where: { $0.kind == .remove }) {
                Button("Исключить", role: .destructive) { remove.run() }
            }
        }
    }

    private func presenceSubtitle(_ member: GroupMemberItem) -> (text: String, isOnline: Bool) {
        if member.isMe { return ("в сети", true) }
        let current = presence.presence(for: member.id)
        if current?.online == true { return ("в сети", true) }
        if let lastSeen = current?.lastSeen {
            return ("был(а) " + PresenceFormatter.relative(from: lastSeen), false)
        }
        return ("был(а) недавно", false)
    }

    private func roleLabel(_ role: UserChatMemberRole) -> String? {
        switch role {
        case .owner: return "владелец"
        case .admin: return "админ"
        case .member: return nil
        }
    }

    private struct MemberAction: Identifiable {
        enum Kind { case makeAdmin, revokeAdmin, transfer, remove }
        let kind: Kind
        let title: String
        let systemImage: String
        var isDestructive = false
        let run: () -> Void
        var id: String { title }
    }

    private func memberActions(_ member: GroupMemberItem, viewerRole: UserChatMemberRole) -> [MemberAction] {
        guard !member.isMe else { return [] }
        var result: [MemberAction] = []
        let peer = member.peer
        if viewerRole.canManageRoles {
            switch member.role {
            case .member:
                result.append(MemberAction(kind: .makeAdmin, title: "Назначить админом", systemImage: "star") {
                    actions.setRole(.admin, for: peer.userId)
                })
            case .admin:
                result.append(MemberAction(kind: .revokeAdmin, title: "Снять админа", systemImage: "star.slash") {
                    actions.setRole(.member, for: peer.userId)
                })
            case .owner:
                break
            }
            if member.role != .owner {
                result.append(MemberAction(kind: .transfer, title: "Передать владение", systemImage: "crown") {
                    confirmation = .transferOwnership(peer)
                })
            }
        }
        if viewerRole.canRemove(member.role) {
            result.append(MemberAction(
                kind: .remove,
                title: "Исключить из группы",
                systemImage: "person.badge.minus",
                isDestructive: true
            ) {
                confirmation = .remove(peer)
            })
        }
        return result
    }

    private func confirmationTitle(group: UserChatGroupInfo, chat: UserChat) -> String {
        switch confirmation {
        case .remove(let peer):
            return "Исключить \(peer.displayName) из группы?"
        case .transferOwnership(let peer):
            return "Передать владение группой \(peer.displayName)? Вы станете админом, а вернуть владение сможет только новый владелец."
        case nil:
            return ""
        }
    }

    private func leaveTitle(group: UserChatGroupInfo, chat: UserChat) -> String {
        if group.viewerRole == .owner, let heir = heir(chat: chat, group: group) {
            return "Выйти из группы «\(group.title)»? Владельцем станет \(heir.displayName)."
        }
        return "Выйти из группы «\(group.title)»? Переписка исчезнет из списка."
    }

    private func heir(chat: UserChat, group: UserChatGroupInfo) -> UserChatPeer? {
        let others = chat.members.filter { $0.userId != currentUserId }
        return others.first { group.role(of: $0.userId) == .admin } ?? others.first
    }
}

nonisolated enum GroupLimits {
    static let maxMembers = 200
}

struct GroupEditView: View {
    @ObservedObject var store: UserMessagingStore
    let chatId: Int
    let group: UserChatGroupInfo

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var avatar: GroupAvatarDraft?
    @State private var removesAvatar = false
    @State private var isSaving = false
    @State private var error: GroupChatErrorText?

    init(store: UserMessagingStore, chatId: Int, group: UserChatGroupInfo) {
        self.store = store
        self.chatId = chatId
        self.group = group
        _title = State(initialValue: group.title)
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var currentAvatar: UserMessagePhoto? {
        removesAvatar ? nil : group.avatar
    }
    private var hasChanges: Bool {
        trimmedTitle != group.title || avatar != nil || removesAvatar
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        GroupAvatarPickerButton(
                            draft: Binding(get: { avatar }, set: { avatar = $0; if $0 != nil { removesAvatar = false } }),
                            currentPhoto: currentAvatar,
                            name: trimmedTitle.isEmpty ? group.title : trimmedTitle,
                            size: 96
                        )
                        if avatar != nil || currentAvatar != nil {
                            Button("Удалить фото", role: .destructive) {
                                avatar = nil
                                removesAvatar = group.avatar != nil
                            }
                            .font(.subheadline)
                        } else {
                            Text("Нажмите, чтобы выбрать фото")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    HStack {
                        TextField("Название группы", text: $title)
                            .onChange(of: title) { _, value in
                                let clamped = GroupTitleRule.clamped(value)
                                if clamped != value { title = clamped }
                            }
                        if GroupTitleRule.serverLength(title) > GroupCreateFlowModel.titleLimit - 20 {
                            Text("\(GroupTitleRule.serverLength(title))/\(GroupCreateFlowModel.titleLimit)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Название")
                }
            }
            .disabled(isSaving)
            .navigationTitle("Изменить группу")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.cancel, besidePrimaryAction: true) { dismiss() }
                SaveToolbarItem(
                    isDisabled: trimmedTitle.isEmpty || !hasChanges,
                    isInProgress: isSaving,
                    action: save
                )
            }
            .alert(
                error?.title ?? "",
                isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }),
                presenting: error
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { error in
                Text(error.message)
            }
        }
        .interactiveDismissDisabled(isSaving || hasChanges)
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            var operation = GroupChatOperation.rename
            do {
                if trimmedTitle != group.title {
                    try await store.renameGroupChat(chatId: chatId, title: trimmedTitle)
                }
                operation = .setAvatar
                if let avatar {
                    try await store.setGroupChatAvatar(chatId: chatId, avatarJPEG: avatar.jpeg)
                } else if removesAvatar {
                    try await store.setGroupChatAvatar(chatId: chatId, avatarJPEG: nil)
                }
                dismiss()
            } catch where !GroupChatErrorText.isSilent(error) {
                self.error = GroupChatErrorText.make(for: error, operation: operation)
            } catch {}
        }
    }
}

struct GroupAddMembersView: View {
    @ObservedObject var store: UserMessagingStore
    let chatId: Int

    @Environment(\.dismiss) private var dismiss
    @StateObject private var picker: GroupMemberPickerModel
    @State private var isAdding = false
    @State private var failure: GroupCreateFailure?

    init(store: UserMessagingStore, chatId: Int, existingMemberIds: Set<String>) {
        self.store = store
        self.chatId = chatId
        _picker = StateObject(wrappedValue: GroupMemberPickerModel(store: store, existingMemberIds: existingMemberIds))
    }

    var body: some View {
        NavigationStack {
            GroupMemberPickerList(model: picker, isDisabled: isAdding)
                .navigationTitle("Добавить участников")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    DismissToolbarItem(.cancel, besidePrimaryAction: true) { dismiss() }
                    SaveToolbarItem(
                        title: "Добавить",
                        isDisabled: picker.selected.isEmpty,
                        isInProgress: isAdding,
                        action: add
                    )
                }
                .alert(
                    failure?.text.title ?? "",
                    isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                    presenting: failure
                ) { failure in
                    if !failure.unavailableUserIds.isEmpty {
                        Button("Убрать из списка") { picker.deselect(userIds: failure.unavailableUserIds) }
                    }
                    Button("OK", role: .cancel) {}
                } message: { failure in
                    Text(failure.text.message)
                }
        }
        .interactiveDismissDisabled(isAdding || !picker.selected.isEmpty)
    }

    private func add() {
        let ids = picker.selected.map(\.userId)
        guard !ids.isEmpty else { return }
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                try await store.addGroupChatMembers(chatId: chatId, memberUserIds: ids)
                dismiss()
            } catch where !GroupChatErrorText.isSilent(error) {
                failure = GroupCreateFailure(
                    text: GroupChatErrorText.make(for: error, operation: .addMembers, name: picker.name(of:)),
                    unavailableUserIds: (error as? UserMessagingMembersUnavailable)?.userIds ?? []
                )
            } catch {}
        }
    }
}
