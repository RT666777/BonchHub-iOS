import SwiftUI

struct SharedTaskView: View {
    let clientID: String
    let onFinish: () -> Void

    @State private var reminder: TaskReminder = .none
    @State private var customReminder = Date().addingTimeInterval(3600)
    @State private var didLoad = false
    @State private var editedPost: GroupPost?
    @State private var reportContext: ReportContext?
    @State private var showsHideConfirmation = false
    @State private var showsDeleteConfirmation = false
    @State private var errorMessage: String?

    private static let presentationBottomGap: CGFloat = 64

    private var store: TasksStore { TasksStore.shared }
    private var task: TaskItem? { store.task(clientID) }
    private var shared: TaskSharedInfo? { task?.shared }
    private var post: GroupPost? { shared.flatMap { GroupBoardStore.shared.post($0.postID) } }

    private var attachments: [TaskSharedAttachment] {
        post?.attachments ?? shared?.attachments ?? []
    }

    var body: some View {
        Group {
            if let task {
                content(task)
            } else {
                ContentUnavailableView("Задачи больше нет", systemImage: "checklist",
                                       description: Text("Староста удалил её или вы скрыли её на другом устройстве."))
            }
        }
        .navigationTitle("Задание группы")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            DismissToolbarItem(.close, besidePrimaryAction: true) { onFinish() }
            if let task, let shared {
                ToolbarItem(placement: .primaryAction) {
                    actionsMenu(task: task, shared: shared)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .confirmationDialog("Скрыть задачу у себя?", isPresented: $showsHideConfirmation, titleVisibility: .visible) {
            Button("Скрыть", role: .destructive) {
                store.delete(clientID)
                HapticManager.shared.notification(.success)
                onFinish()
            }
        } message: {
            Text("У группы она останется. Вернуть можно в разделе «Группа».")
        }
        .confirmationDialog("Удалить у всей группы?", isPresented: $showsDeleteConfirmation, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { deleteForAll() }
        } message: {
            Text("Задание исчезнет у всех, в том числе из задач.")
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
        .sheet(item: $editedPost) { post in
            NavigationStack {
                GroupPostComposerView(mode: .edit(post))
            }
        }
        .sheet(item: $reportContext) { context in
            ReportSheet(context: context)
        }
        .onAppear(perform: load)
        .onChange(of: reminder) { _, _ in saveReminder() }
        .onChange(of: customReminder) { _, _ in saveReminder() }
    }

    private func content(_ task: TaskItem) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                GroupCard {
                    VStack(alignment: .leading, spacing: 14) {
                        if shared != nil {
                            GroupPostAuthorHeader(name: authorName, caption: authorCaption)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(task.title)
                                .font(.title2.bold())
                                .strikethrough(task.isCompleted, color: .secondary)
                                .textSelection(.enabled)
                            if let notes = task.notes, !notes.isEmpty {
                                Text(notes)
                                    .textSelection(.enabled)
                            }
                        }
                        if let subgroup = shared?.subgroup {
                            Label("Подгруппа \(subgroup)", systemImage: "person.2")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        completionButton(task)
                    }
                }

                if !attachments.isEmpty {
                    GroupCard(title: "Вложения", symbol: "paperclip") {
                        GroupAttachmentsView(attachments: attachments)
                    }
                }

                if let lesson = task.lesson {
                    GroupCard(title: "К паре", symbol: "calendar", tint: .red) {
                        VStack(alignment: .leading, spacing: 8) {
                            TaskLessonRow(lesson: lesson, showsDay: true)
                            if lesson.state == .moved {
                                Text("Пару перенесли — задание передвинулось вместе с ней.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            } else if lesson.state == .cancelled {
                                Text("Пару убрали из расписания. Уточните срок у старосты.")
                                    .font(.footnote)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }

                GroupCard(title: "Напоминание", symbol: "bell.fill", tint: .orange) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Напомнить")
                            Spacer(minLength: 8)
                            Picker("Напомнить", selection: reminderChoice) {
                                Text("Нет").tag(ReminderChoice.none)
                                Text("За час до пары").tag(ReminderChoice.hourBefore)
                                Text("В день срока, в 9:00").tag(ReminderChoice.morning)
                                Text("Накануне, в 18:00").tag(ReminderChoice.eveningBefore)
                                Text("В своё время").tag(ReminderChoice.custom)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        if case .at = reminder {
                            DatePicker("Когда", selection: $customReminder, in: Date()...)
                        }
                    }
                }
            }
            .padding(16)
        }
        .scrollClipDisabled()
        .bottomScrollEdgeHidden()
        .background {
            Color(UIColor.systemGroupedBackground)
                .padding(.bottom, -Self.presentationBottomGap)
                .ignoresSafeArea()
        }
    }

    private func completionButton(_ task: TaskItem) -> some View {
        GroupCompletionButton(isCompleted: task.isCompleted) {
            let value = !task.isCompleted
            withAnimation(.snappy(duration: 0.35)) {
                store.setCompleted(clientID, value)
            }
            if value { HapticManager.shared.notification(.success) } else { HapticManager.shared.impact(.light) }
        }
    }

    private func actionsMenu(task: TaskItem, shared: TaskSharedInfo) -> some View {
        Menu {
            if shared.canEdit, let post {
                Button {
                    editedPost = post
                } label: {
                    Label("Изменить для всей группы", systemImage: "pencil")
                }
            }
            if !isMine {
                Button {
                    showsHideConfirmation = true
                } label: {
                    Label("Скрыть у себя", systemImage: "eye.slash")
                }
            }
            if !shared.canEdit {
                Button {
                    reportContext = Self.report(task: task, shared: shared)
                } label: {
                    Label("Пожаловаться", systemImage: "exclamationmark.bubble")
                }
            }
            if post?.canDelete == true {
                Divider()
                Button(role: .destructive) {
                    showsDeleteConfirmation = true
                } label: {
                    Label("Удалить у всех", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Действия")
    }

    private var isMine: Bool { post?.isMine ?? false }

    private var authorName: String {
        if isMine { return "Вы" }
        return post?.author?.name ?? shared?.authorName ?? GroupRole.title(shared?.authorRole)
    }

    private var authorCaption: String {
        var parts = [GroupRole.title(post?.author?.role ?? shared?.authorRole)]
        if let created = post?.createdAt {
            parts.append(created.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }

    static func report(task: TaskItem, shared: TaskSharedInfo) -> ReportContext {
        ReportContext(
            subject: "Жалоба на задание группы",
            locationType: "group_post",
            locationId: String(shared.postID),
            metadata: [
                "post_id": .number(Double(shared.postID)),
                "group_id": .number(Double(shared.groupID)),
                "post_title": .string(String(task.title.prefix(500))),
            ]
        )
    }

    private enum ReminderChoice: Hashable {
        case none, hourBefore, morning, eveningBefore, custom
    }

    private var reminderChoice: Binding<ReminderChoice> {
        Binding {
            switch reminder {
            case .none: return .none
            case .hourBefore: return .hourBefore
            case .morning: return .morning
            case .eveningBefore: return .eveningBefore
            case .at: return .custom
            }
        } set: { choice in
            HapticManager.shared.selection()
            switch choice {
            case .none: reminder = .none
            case .hourBefore: reminder = .hourBefore
            case .morning: reminder = .morning
            case .eveningBefore: reminder = .eveningBefore
            case .custom: reminder = .at(customReminder)
            }
        }
    }

    private func load() {
        guard !didLoad, let task else { return }
        didLoad = true
        reminder = task.reminder
        if case let .at(moment) = task.reminder { customReminder = moment }
    }

    private func saveReminder() {
        guard didLoad else { return }
        let reminder: TaskReminder
        if case .at = self.reminder { reminder = .at(customReminder) } else { reminder = self.reminder }
        guard store.task(clientID)?.reminder != reminder else { return }
        store.update(clientID) { $0.reminder = reminder }
        if reminder != .none {
            Task { _ = await TaskReminderScheduler.shared.requestAuthorizationIfNeeded() }
        }
    }

    private func deleteForAll() {
        guard let postID = shared?.postID else { return }
        Task {
            do {
                try await GroupBoardStore.shared.delete(postID: postID)
                HapticManager.shared.notification(.success)
                onFinish()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? "Попробуйте ещё раз."
            }
        }
    }
}

struct GroupCompletionButton: View {
    let isCompleted: Bool
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                Text(isCompleted ? "Выполнено" : "Отметить выполненным")
            }
            .id(isCompleted)
            .transition(.blurReplace.combined(with: .scale(0.85)))
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .animation(isCompleted ? .bouncy(duration: 0.4, extraBounce: 0.15) : .snappy(duration: 0.3),
                       value: isCompleted)
        }
        .controlSize(.large)
        .tint(isCompleted ? .green : .accentColor)
        .animation(.easeInOut(duration: 0.3), value: isCompleted)
        .accessibilityAddTraits(isCompleted ? .isSelected : [])

        if #available(iOS 26.0, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }
}

extension View {
    @ViewBuilder
    func bottomScrollEdgeHidden() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .bottom)
        } else {
            self
        }
    }
}
