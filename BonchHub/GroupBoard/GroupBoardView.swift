import SwiftUI

struct GroupBoardView: View {
    enum Tab: Hashable {
        case announcements
        case homework
    }

    @State private var tab: Tab = .announcements
    @State private var composer: GroupPostComposerView.Mode?
    @State private var openedPost: GroupPost?
    @State private var openedTask: TaskEditorView.Mode?
    @State private var showsHidden = false
    @State private var showsInfo = false
    @State private var rejectedProposal: GroupPost?
    @State private var errorMessage: String?
    @State private var busyPostID: Int?

    private var store: GroupBoardStore { GroupBoardStore.shared }
    private var tasks: TasksStore { TasksStore.shared }

    var body: some View {
        Group {
            if store.isAvailable {
                list
            } else if store.isLoaded, let problem = store.problem {
                ContentUnavailableView {
                    Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(problem)
                } actions: {
                    Button("Повторить") { store.sync() }
                }
            } else if store.isLoaded {
                ContentUnavailableView(
                    "Группа не определена",
                    systemImage: "person.3",
                    description: Text("Раздел работает по группе из личного кабинета. Если кабинет привязан недавно — загляните чуть позже.")
                )
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store.group?.name ?? "Группа")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if store.isAvailable {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showsInfo = true
                    } label: {
                        Image(systemName: "person.2")
                    }
                    .accessibilityLabel("О группе")
                }
            }
            if store.isStaff {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            composer = .create(kind: .announcement, lesson: nil, sourceTask: nil)
                        } label: {
                            Label("Объявление", systemImage: "megaphone")
                        }
                        Button {
                            composer = .create(kind: .homework, lesson: nil, sourceTask: nil)
                        } label: {
                            Label("Задание", systemImage: "book.closed")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Опубликовать")
                }
            } else if store.isAvailable {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        composer = .create(kind: .homework, lesson: nil, sourceTask: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Предложить задание")
                }
            }
        }
        .refreshable {
            await store.refresh()
            await tasks.refresh()
        }
        .sheet(item: $composer) { mode in
            NavigationStack {
                GroupPostComposerView(mode: mode)
            }
        }
        .sheet(item: $openedPost) { post in
            GroupAnnouncementSheet(postID: post.id, fallback: post)
        }
        .sheet(item: $openedTask) { mode in
            NavigationStack {
                TaskEditorView(mode: mode)
            }
        }
        .sheet(isPresented: $showsInfo) {
            GroupBoardInfoSheet()
        }
        .confirmationDialog(
            "Отклонить предложение?",
            isPresented: Binding(get: { rejectedProposal != nil }, set: { if !$0 { rejectedProposal = nil } }),
            titleVisibility: .visible,
            presenting: rejectedProposal
        ) { post in
            Button("Отклонить", role: .destructive) { resolve(post, approve: false) }
        } message: { post in
            Text("\(post.proposedBy?.name ?? "Автор") узнает, что предложение не опубликовано.")
        }
        .errorHaptic(on: errorMessage)
        .alert("Не получилось", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            store.sync()
            consumeFocus()
        }
        .onChange(of: store.focusRequest) { _, _ in consumeFocus() }
    }

    private var list: some View {
        List {
            Picker("Раздел", selection: $tab.withSelectionHaptic()) {
                Text("Объявления").tag(Tab.announcements)
                Text(proposalsTabTitle).tag(Tab.homework)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowSeparator(.hidden)

            switch tab {
            case .announcements:
                announcementsSection
            case .homework:
                if store.isStaff, !store.proposals.isEmpty {
                    proposalsSection
                } else if !store.isStaff, !(store.proposals.isEmpty && store.rejectedProposals.isEmpty) {
                    myProposalsSection
                }
                homeworkSections
            }
        }
        .winterListBackground()
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 8, for: .scrollContent)
    }

    private var proposalsTabTitle: String {
        guard store.isStaff, !store.proposals.isEmpty else { return "Задания" }
        return "Задания · \(store.proposals.count)"
    }

    private var emptyText: String {
        store.overview?.starosta == nil ? "В группе пока нет старосты" : "Староста пока ничего не публиковал"
    }

    private func emptyState(_ title: String, symbol: String) -> some View {
        Section {
            ContentUnavailableView(title, systemImage: symbol, description: Text(emptyText))
                .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var announcementsSection: some View {
        let items = store.announcements
        if items.isEmpty {
            emptyState("Объявлений пока нет", symbol: "megaphone")
        } else {
            Section {
                ForEach(items) { post in
                    Button {
                        openedPost = post
                    } label: {
                        GroupPostRow(post: post, style: .announcement, showsUnreadDot: !post.isRead && !post.isMine)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var homeworkSections: some View {
        let now = Date()
        let visible = store.homework.filter { !$0.isHidden }
        let upcoming = visible.filter { ($0.lesson?.startsAt ?? .distantFuture) >= Calendar.currentRu.startOfDay(for: now) }
        let past = visible.filter { !upcoming.contains($0) }.reversed()
        let hidden = store.homework.filter(\.isHidden)

        if visible.isEmpty && hidden.isEmpty {
            emptyState("Заданий пока нет", symbol: "book.closed")
        }

        ForEach(TaskLessonCatalog.grouped(upcoming.compactMap(\.lesson)), id: \.day) { day in
            Section(Formatters.dayTitle(for: day.day)) {
                ForEach(upcoming.filter { post in
                    post.lesson.map { Calendar.currentRu.isDate($0.day, inSameDayAs: day.day) } ?? false
                }) { post in
                    homeworkRow(post, showsDay: false)
                }
            }
        }

        if !past.isEmpty {
            Section("Прошедшие") {
                ForEach(Array(past)) { post in
                    homeworkRow(post, showsDay: true)
                }
            }
        }

        if !hidden.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $showsHidden.animation()) {
                    ForEach(hidden) { post in
                        HStack(spacing: 12) {
                            GroupPostRow(post: post, style: .homework(showsDay: true), isDimmed: true)
                            Button("Вернуть") { restore(post) }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .controlSize(.small)
                                .disabled(busyPostID == post.id)
                        }
                    }
                } label: {
                    Label("Скрытые · \(hidden.count)", systemImage: "eye.slash")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func homeworkRow(_ post: GroupPost, showsDay: Bool) -> some View {
        let copy = tasks.task(forPost: post.id)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let copy {
                Button {
                    tasks.setCompleted(copy.clientID, !copy.isCompleted)
                    if !copy.isCompleted {
                        HapticManager.shared.notification(.success)
                    } else {
                        HapticManager.shared.impact(.light)
                    }
                } label: {
                    TaskCheckmark(isCompleted: copy.isCompleted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.isCompleted ? "Выполнено" : "Не выполнено")
            }
            Button {
                open(post)
            } label: {
                GroupPostRow(post: post, style: .homework(showsDay: showsDay), isCompleted: copy?.isCompleted ?? false)
            }
            .buttonStyle(.plain)
        }
    }

    private var proposalsSection: some View {
        Section {
            ForEach(store.proposals) { post in
                GroupPostRow(post: post, style: .proposal) {
                    if busyPostID == post.id {
                        ProgressView()
                    } else {
                        HStack(spacing: 10) {
                            GroupRoundActionButton(symbol: "xmark", label: "Отклонить", tint: .red) {
                                HapticManager.shared.impact(.medium)
                                rejectedProposal = post
                            }
                            GroupRoundActionButton(symbol: "checkmark", label: "Опубликовать", isProminent: true) {
                                resolve(post, approve: true)
                            }
                        }
                    }
                }
                .onTapGesture { composer = .resolve(post) }
                .swipeActions(edge: .leading) {
                    Button {
                        resolve(post, approve: true)
                    } label: {
                        Label("Опубликовать", systemImage: "checkmark")
                    }
                    .tint(.green)
                }
                .swipeActions(edge: .trailing) {
                    Button {
                        rejectedProposal = post
                    } label: {
                        Label("Отклонить", systemImage: "xmark")
                    }
                    .tint(.red)
                }
                .contextMenu {
                    Button {
                        resolve(post, approve: true)
                    } label: {
                        Label("Опубликовать", systemImage: "checkmark.circle")
                    }
                    Button {
                        composer = .resolve(post)
                    } label: {
                        Label("Поправить и опубликовать", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        rejectedProposal = post
                    } label: {
                        Label("Отклонить", systemImage: "xmark.circle")
                    }
                }
            }
        } header: {
            Text("Предложения · \(store.proposals.count)")
        }
    }

    private var myProposalsSection: some View {
        Section {
            ForEach(store.proposals + store.rejectedProposals) { post in
                HStack(alignment: .center, spacing: 10) {
                    GroupPostRow(post: post, style: .proposal)
                    let isRejected = post.status == .rejected
                    Text(isRejected ? "Отклонено" : "Ждёт старосту")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isRejected ? Color.red : Color.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((isRejected ? Color.red : Color.orange).opacity(0.15), in: Capsule())
                        .fixedSize()
                }
                .swipeActions {
                    if post.status == .proposed {
                        Button("Отозвать", role: .destructive) { withdraw(post) }
                    }
                }
            }
        } header: {
            Text("Ваши предложения")
        }
    }

    private func open(_ post: GroupPost) {
        if let copy = tasks.task(forPost: post.id) {
            openedTask = .edit(clientID: copy.clientID)
        } else {
            openedPost = post
        }
    }

    private func consumeFocus() {
        guard let id = store.takeFocusRequest() else { return }
        if let post = store.post(id) {
            if post.isHomework { tab = .homework }
            open(post)
        } else if let copy = tasks.task(forPost: id) {
            tab = .homework
            openedTask = .edit(clientID: copy.clientID)
        }
    }

    private func resolve(_ post: GroupPost, approve: Bool) {
        busyPostID = post.id
        Task {
            defer { busyPostID = nil }
            do {
                try await store.resolve(postID: post.id, approve: approve)
                HapticManager.shared.notification(.success)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
            }
        }
    }

    private func withdraw(_ post: GroupPost) {
        Task {
            do {
                try await store.delete(postID: post.id)
                HapticManager.shared.notification(.success)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
            }
        }
    }

    private func restore(_ post: GroupPost) {
        busyPostID = post.id
        Task {
            defer { busyPostID = nil }
            do {
                try await store.restore(postID: post.id)
                HapticManager.shared.notification(.success)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
            }
        }
    }
}

struct GroupPostRow<Accessory: View>: View {
    enum Style: Equatable {
        case announcement
        case homework(showsDay: Bool)
        case proposal
    }

    let post: GroupPost
    var style: Style
    var showsUnreadDot = false
    var isCompleted = false
    var isDimmed = false
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 3) {
                Text(post.title)
                    .font(.body.weight(showsUnreadDot ? .semibold : .regular))
                    .strikethrough(isCompleted, color: .secondary)
                    .foregroundStyle(isCompleted || isDimmed ? .secondary : .primary)
                    .lineLimit(2)
                if let body = post.body, !body.isEmpty {
                    Text(body)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    Text(metaLine)
                        .lineLimit(style == .proposal ? 2 : 1)
                    Spacer(minLength: 0)
                    accessory
                    if style == .announcement, let read = post.readCount, let audience = post.audienceCount {
                        HStack(spacing: 3) {
                            Image(systemName: "eye")
                                .imageScale(.small)
                            Text("\(read)/\(audience)")
                                .monospacedDigit()
                        }
                        .fixedSize()
                        .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Прочитали \(read) из \(audience)")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: Accessory.self == EmptyView.self ? .combine : .contain)
    }

    @ViewBuilder
    private var leading: some View {
        switch style {
        case .announcement:
            GroupPostTile(symbol: post.tileSymbol, color: post.tileColor)
                .overlay(alignment: .topTrailing) {
                    if showsUnreadDot {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color(UIColor.secondarySystemGroupedBackground), lineWidth: 2))
                            .offset(x: 3, y: -3)
                            .accessibilityLabel("Не прочитано")
                    }
                }
        case .proposal:
            AvatarView(url: nil, name: post.proposedBy?.name ?? "?", size: 32)
                .accessibilityHidden(true)
        case .homework:
            EmptyView()
        }
    }

    private var metaLine: String {
        var parts: [String] = []
        switch style {
        case .announcement:
            parts.append(post.isMine ? "Вы" : (post.authorFirstName ?? GroupRole.title(post.author?.role)))
            parts.append(post.createdAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
        case let .homework(showsDay):
            if let lesson = post.lesson {
                parts.append(showsDay
                             ? "\(lesson.shortSubject), \(TaskLessonCatalog.shortDescription(lesson))"
                             : "\(lesson.subject) · \(lesson.timeStart)")
            }
            if !post.isMine, let name = post.authorFirstName { parts.append(name) }
        case .proposal:
            if let proposer = post.proposedBy, !post.isMine { parts.append(proposer.name) }
            if let lesson = post.lesson {
                parts.append("\(lesson.shortSubject), \(TaskLessonCatalog.shortDescription(lesson))")
            }
        }
        if let subgroup = post.subgroup { parts.append("подгр. \(subgroup)") }
        if post.photoCount > 0 { parts.append("\(post.photoCount) фото") }
        let files = post.attachments.count - post.photoCount
        if files > 0 { parts.append(TaskSharedInfo.filesWord(files)) }
        return parts.joined(separator: " · ")
    }
}

extension GroupPostRow where Accessory == EmptyView {
    init(post: GroupPost, style: Style, showsUnreadDot: Bool = false, isCompleted: Bool = false, isDimmed: Bool = false) {
        self.init(post: post, style: style, showsUnreadDot: showsUnreadDot, isCompleted: isCompleted,
                  isDimmed: isDimmed) { EmptyView() }
    }
}

struct GroupBoardInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    private var store: GroupBoardStore { GroupBoardStore.shared }

    var body: some View {
        NavigationStack {
            List {
                if let overview = store.overview {
                    Section {
                        if let starosta = overview.starosta {
                            personRow(name: starosta.name, role: "Староста", isMe: overview.role == GroupRole.starosta)
                        } else {
                            Text("Старосты пока нет")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(overview.assistants) { assistant in
                            personRow(name: assistant.name, role: "Помощник старосты", isMe: false)
                        }
                        if overview.canManageAssistants {
                            NavigationLink {
                                GroupAssistantsView()
                            } label: {
                                Label {
                                    LabeledContent("Помощники", value: overview.assistants.isEmpty
                                                   ? "назначить" : "\(overview.assistants.count) из \(overview.maxAssistants)")
                                } icon: {
                                    Image(systemName: "person.badge.plus")
                                }
                            }
                        }
                    } header: {
                        Text("Публикуют")
                    } footer: {
                        Text(GroupBoardRules.membersLine(overview.memberCount))
                    }
                }

                Section {
                    Picker("Моя подгруппа", selection: Binding(
                        get: { store.overview?.subgroup ?? 0 },
                        set: { value in
                            HapticManager.shared.selection()
                            setSubgroup(value)
                        }
                    )) {
                        Text("Не выбрана").tag(0)
                        ForEach(1...4, id: \.self) { number in
                            Text("\(number)").tag(number)
                        }
                    }
                }
            }
            .navigationTitle(store.group?.name ?? "Группа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.close) { dismiss() }
            }
            .errorHaptic(on: errorMessage)
            .alert("Не получилось", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func personRow(name: String, role: String, isMe: Bool) -> some View {
        HStack(spacing: 12) {
            AvatarView(url: nil, name: name, size: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(isMe && name != "Вы" ? "\(name) (вы)" : name)
                Text(role)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func setSubgroup(_ value: Int) {
        Task {
            do {
                try await store.setSubgroup(value == 0 ? nil : value)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
            }
        }
    }
}

struct GroupAssistantsView: View {
    @State private var members: [GroupMember] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var store: GroupBoardStore { GroupBoardStore.shared }

    var body: some View {
        List {
            Section {
                ForEach(members) { member in
                    HStack {
                        Text(member.name)
                        Spacer()
                        if member.role == GroupRole.assistant {
                            Button("Снять", role: .destructive) { set(member, false) }
                                .buttonStyle(.bordered)
                        } else {
                            Button("Назначить") { set(member, true) }
                                .buttonStyle(.bordered)
                                .disabled(assistantCount >= (store.overview?.maxAssistants ?? 2))
                        }
                    }
                }
            } footer: {
                Text("Помощники публикуют объявления и задания и подтверждают предложения.")
            }
        }
        .overlay {
            if isLoading {
                ProgressView()
            } else if members.isEmpty {
                ContentUnavailableView("Пока никого", systemImage: "person.2",
                                       description: Text("Одногруппники появятся здесь, когда привяжут личный кабинет в приложении."))
            }
        }
        .navigationTitle("Помощники")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .errorHaptic(on: errorMessage)
        .alert("Не получилось", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var assistantCount: Int { members.filter { $0.role == GroupRole.assistant }.count }

    private func load() async {
        defer { isLoading = false }
        do {
            members = try await store.members()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
        }
    }

    private func set(_ member: GroupMember, _ isAssistant: Bool) {
        Task {
            do {
                try await store.setAssistant(userID: member.userId, isAssistant: isAssistant)
                HapticManager.shared.notification(.success)
                members = try await store.members()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
            }
        }
    }
}
