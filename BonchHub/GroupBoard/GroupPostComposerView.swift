import SwiftUI

struct GroupPostComposerView: View {
    enum Mode: Equatable {
        case create(kind: GroupPostKind, lesson: TaskLessonLink?, sourceTask: TaskItem?)
        case edit(GroupPost)
        case resolve(GroupPost)
    }

    let mode: Mode
    var onFinish: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var clientID = UUID().uuidString
    @State private var title = ""
    @State private var text = ""
    @State private var subgroup = 0
    @State private var lesson: TaskLessonLink?
    @State private var bindsLesson = false
    @State private var isImportant = false
    @State private var hasExpiry = false
    @State private var expiresAt = Date().addingTimeInterval(7 * 86_400)
    @State private var attachments = GroupComposerAttachments()
    @State private var existingHomework: [GroupPost] = []
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var showsRejectConfirmation = false
    @FocusState private var focusesTitle: Bool

    private var store: GroupBoardStore { GroupBoardStore.shared }

    private var kind: GroupPostKind {
        switch mode {
        case let .create(kind, _, _): return kind
        case let .edit(post), let .resolve(post): return post.kind
        }
    }

    private var isStaff: Bool { store.isStaff }
    private var isProposal: Bool {
        if case .create = mode { return !isStaff }
        return false
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canSend: Bool {
        !trimmedTitle.isEmpty && !isSending && !attachments.isUploading
            && (kind == .announcement || lesson != nil)
    }

    private var navigationTitle: String {
        switch mode {
        case .create:
            if isProposal { return "Предложить группе" }
            return kind == .announcement ? "Объявление" : "Задание"
        case .edit: return kind == .announcement ? "Объявление" : "Задание"
        case .resolve: return "Предложение"
        }
    }

    private var sendTitle: String {
        switch mode {
        case .create: return isProposal ? "Предложить" : "Опубликовать"
        case .edit: return "Сохранить"
        case .resolve: return "Опубликовать"
        }
    }

    var body: some View {
        Form {
            if case let .resolve(post) = mode, let proposer = post.proposedBy {
                Section {
                    HStack(spacing: 12) {
                        AvatarView(url: nil, name: proposer.name, size: 36)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(proposer.name)
                            Text("предлагает задание")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            Section {
                TextField(kind == .announcement ? "Заголовок" : "Что задано", text: $title, axis: .vertical)
                    .font(.body.weight(.medium))
                    .focused($focusesTitle)
                TextField("Подробности", text: $text, axis: .vertical)
                    .lineLimit(3...10)
            }

            if kind == .homework {
                lessonSection
            } else {
                importanceSection
            }

            audienceSection

            GroupComposerAttachmentsSection(model: attachments)

            if kind == .announcement {
                announcementExtrasSection
            }

            if !existingHomework.isEmpty, isProposal {
                Section {
                    ForEach(existingHomework) { post in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(post.title)
                            if let body = post.body, !body.isEmpty {
                                Text(body).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                            }
                        }
                    }
                } header: {
                    Text("К этой паре уже задано")
                }
            }

            if case .resolve = mode {
                Section {
                    Button("Отклонить предложение", role: .destructive) {
                        showsRejectConfirmation = true
                    }
                    .disabled(isSending)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            DismissToolbarItem(.cancel, besidePrimaryAction: true) {
                finish()
            }
            SaveToolbarItem(title: sendTitle, isDisabled: !canSend) {
                send()
            }
        }
        .overlay {
            if isSending {
                ProgressView()
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .interactiveDismissDisabled(isSending || !trimmedTitle.isEmpty)
        .errorHaptic(on: errorMessage)
        .alert("Не получилось", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog("Отклонить предложение?", isPresented: $showsRejectConfirmation, titleVisibility: .visible) {
            Button("Отклонить", role: .destructive) { reject() }
        } message: {
            Text("Автор узнает, что предложение не опубликовано.")
        }
        .presentationDetents([.large])
        .onAppear(perform: loadIfNeeded)
        .task {
            guard case .create = mode, trimmedTitle.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(450))
            focusesTitle = true
        }
        .task(id: lesson?.key) {
            guard isProposal, kind == .homework, let lesson else {
                existingHomework = []
                return
            }
            existingHomework = await store.lessonHomework(for: lesson)
        }
    }

    private var lessonSection: some View {
        Section {
            lessonPicker
        } header: {
            Text("Пара")
        }
    }

    private var lessonPicker: some View {
        NavigationLink {
            TaskLessonPickerView(selection: $lesson)
        } label: {
            if let lesson {
                TaskLessonRow(lesson: lesson, showsDay: true)
            } else {
                Text("Выбрать пару").foregroundStyle(.tint)
            }
        }
    }

    private var importanceSection: some View {
        Section {
            Toggle(isOn: $isImportant) {
                Label {
                    Text("Важное")
                } icon: {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                }
            }
        } footer: {
            if isImportant {
                Text("Всем придёт уведомление.")
            }
        }
    }

    private var announcementExtrasSection: some View {
        Section {
            Toggle("Привязать к паре", isOn: $bindsLesson.animation())
            if bindsLesson {
                lessonPicker
            }
            Toggle("Показывать до даты", isOn: $hasExpiry.animation())
            if hasExpiry {
                DatePicker("Срок", selection: $expiresAt, in: Date()..., displayedComponents: [.date, .hourAndMinute])
            }
        } header: {
            Text("Дополнительно")
        }
    }

    private var audienceSection: some View {
        Section {
            Picker("Кому", selection: $subgroup.withSelectionHaptic()) {
                Text("Вся группа").tag(0)
                ForEach(1...4, id: \.self) { number in
                    Text("Подгруппа \(number)").tag(number)
                }
            }
        } footer: {
            if !isProposal, let overview = store.overview {
                Text(GroupBoardRules.audienceLine(memberCount: max(0, overview.memberCount - 1), groupName: overview.group?.name)
                     + (subgroup == 0 ? "." : ", кроме других подгрупп."))
            }
        }
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        switch mode {
        case let .create(_, link, sourceTask):
            lesson = link
            bindsLesson = link != nil
            if let sourceTask {
                title = sourceTask.title
                text = sourceTask.notes ?? ""
            }
            expiresAt = GroupBoardRules.defaultExpiry(lesson: link, now: Date())
        case let .edit(post), let .resolve(post):
            clientID = post.clientID
            title = post.title
            text = post.body ?? ""
            subgroup = post.subgroup ?? 0
            lesson = post.lesson
            bindsLesson = post.lesson != nil
            isImportant = post.isImportant
            if let expiry = post.expiresAt {
                hasExpiry = true
                expiresAt = expiry
            }
            attachments = GroupComposerAttachments(existing: post.attachments)
        }
    }

    private func makeBody() -> GroupPostBody {
        var body = GroupPostBody()
        body.title = trimmedTitle
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        body.body = .some(text.isEmpty ? nil : text)
        body.subgroup = subgroup
        let link = (kind == .homework || bindsLesson) ? lesson : nil
        body.lesson = .some(link.map(TaskLessonDTO.init))
        if kind == .announcement {
            body.isImportant = isImportant
            body.expiresAt = .some(hasExpiry ? TaskDates.string(from: expiresAt) : nil)
        }
        body.attachmentIds = attachments.attachmentIDs
        return body
    }

    private func send() {
        guard canSend else { return }
        var body = makeBody()
        isSending = true
        Task {
            defer { isSending = false }
            do {
                switch mode {
                case let .create(kind, _, sourceTask):
                    body.clientId = clientID
                    body.kind = kind
                    body.sourceTaskId = sourceTask?.serverID
                    try await store.create(body)
                case let .edit(post):
                    try await store.update(postID: post.id, body)
                case let .resolve(post):
                    try await store.resolve(postID: post.id, approve: true, body)
                }
                HapticManager.shared.notification(.success)
                finish()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? "Попробуйте ещё раз."
            }
        }
    }

    private func reject() {
        guard case let .resolve(post) = mode else { return }
        isSending = true
        Task {
            defer { isSending = false }
            do {
                try await store.resolve(postID: post.id, approve: false)
                HapticManager.shared.notification(.success)
                finish()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? "Попробуйте ещё раз."
            }
        }
    }

    private func finish() {
        if let onFinish {
            onFinish()
        } else {
            dismiss()
        }
    }
}

extension GroupPostComposerView.Mode: Identifiable {
    var id: String {
        switch self {
        case let .create(kind, lesson, source):
            return "create-\(kind.rawValue)-\(lesson.map { TaskDates.dayString($0.day) + $0.pairNumber } ?? "")-\(source?.clientID ?? "")"
        case let .edit(post): return "edit-\(post.id)"
        case let .resolve(post): return "resolve-\(post.id)"
        }
    }
}
