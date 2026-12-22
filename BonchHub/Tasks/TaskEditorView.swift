import SwiftUI
import UIKit

struct TaskEditorView: View {
    enum Mode: Equatable {
        case edit(clientID: String)
        case create(lesson: TaskLessonLink?)
    }

    enum DueKind: Hashable {
        case none
        case lesson
        case date
    }

    let mode: Mode
    var onFinish: (() -> Void)?
    var onCreate: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var dueKind: DueKind = .none
    @State private var lesson: TaskLessonLink?
    @State private var carryOver = false
    @State private var date = Calendar.currentRu.startOfDay(for: Date().addingTimeInterval(86_400))
    @State private var hasTime = false
    @State private var reminder: TaskReminder = .none
    @State private var customReminder = Date().addingTimeInterval(3600)
    @State private var isCompleted = false
    @State private var original: TaskItem?
    @State private var didLoad = false
    @State private var showsDeleteConfirmation = false
    private enum Field: Hashable {
        case title
        case notes
    }

    @FocusState private var focusedField: Field?

    @State private var sharesWithGroup = false
    @State private var groupSubgroup = 0
    @State private var groupAttachments = GroupComposerAttachments()
    @State private var groupClientID = UUID().uuidString
    @State private var isPublishing = false
    @State private var publishError: String?
    @State private var existingHomework: [GroupPost] = []
    @State private var sharingComposer: GroupPostComposerView.Mode?

    private var store: TasksStore { TasksStore.shared }
    private var groupBoard: GroupBoardStore { GroupBoardStore.shared }

    private var sharedClientID: String? {
        guard case let .edit(clientID) = mode, store.task(clientID)?.isShared == true else { return nil }
        return clientID
    }

    private var canShareWithGroup: Bool {
        guard dueKind == .lesson, let lesson, let group = groupBoard.group else { return false }
        return lesson.groupID == group.id
    }

    private var isCreating: Bool {
        if case .create = mode { return true }
        return false
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        if let sharedClientID {
            SharedTaskView(clientID: sharedClientID, onFinish: finish)
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section {
                TextField("Название", text: $title, axis: .vertical)
                    .font(.body.weight(.medium))
                    .focused($focusedField, equals: .title)
                    .submitLabel(.done)
                TextField("Заметка", text: $notes, axis: .vertical)
                    .lineLimit(2...8)
                    .focused($focusedField, equals: .notes)
            }

            dueSection
            if isCreating, canShareWithGroup {
                groupSection
                if sharesWithGroup {
                    GroupComposerAttachmentsSection(model: groupAttachments)
                    if !groupBoard.isStaff, !existingHomework.isEmpty {
                        existingHomeworkSection
                    }
                }
            }
            reminderSection

            if !isCreating, canShareWithGroup, let original, !original.isShared {
                Section {
                    Button {
                        sharingComposer = .create(kind: .homework, lesson: lesson, sourceTask: original)
                    } label: {
                        Label(groupBoard.isStaff ? "Поделиться с группой" : "Предложить группе",
                              systemImage: "person.2.fill")
                    }
                } footer: {
                    Text(groupBoard.isStaff
                         ? "Задача появится у всей группы, а у вас станет общей — с вашей отметкой."
                         : "Староста подтвердит — и задача появится у всей группы.")
                }
            }

            if !isCreating {
                Section {
                    Toggle("Выполнено", isOn: $isCompleted)
                }
                Section {
                    Button("Удалить задачу", role: .destructive) {
                        showsDeleteConfirmation = true
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .dismissesKeyboardOnTap($focusedField)
        .navigationTitle(isCreating ? "Новая задача" : "Задача")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            DismissToolbarItem(.cancel, besidePrimaryAction: true) {
                finish()
            }
            SaveToolbarItem(title: saveTitle, isDisabled: trimmedTitle.isEmpty || isPublishing
                            || (sharesWithGroup && groupAttachments.isUploading)) {
                save()
            }
        }
        .overlay {
            if isPublishing {
                ProgressView()
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .alert("Не получилось", isPresented: Binding(
            get: { publishError != nil },
            set: { if !$0 { publishError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(publishError ?? "")
        }
        .sheet(item: $sharingComposer) { mode in
            NavigationStack {
                GroupPostComposerView(mode: mode) {
                    sharingComposer = nil
                    finish()
                }
            }
        }
        .task(id: sharesWithGroup ? lesson?.key : nil) {
            guard sharesWithGroup, !groupBoard.isStaff, let lesson else {
                existingHomework = []
                return
            }
            existingHomework = await groupBoard.lessonHomework(for: lesson)
        }
        .interactiveDismissDisabled(hasChanges || isPublishing)
        .confirmationDialog("Удалить задачу?", isPresented: $showsDeleteConfirmation, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if case let .edit(clientID) = mode {
                    store.delete(clientID)
                }
                finish()
            }
        }
        .onAppear(perform: loadIfNeeded)
    }

    private var dueSection: some View {
        Section {
            Picker("Срок", selection: $dueKind) {
                Text("Нет").tag(DueKind.none)
                Text("К паре").tag(DueKind.lesson)
                Text("К дате").tag(DueKind.date)
            }
            .pickerStyle(.segmented)

            switch dueKind {
            case .none:
                EmptyView()
            case .lesson:
                lessonRows
                if lesson != nil, !sharesWithGroup {
                    Toggle("Переносить до выполнения", isOn: $carryOver)
                }
            case .date:
                DatePicker("Дата", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                Toggle("Время", isOn: $hasTime.animation())
                if hasTime {
                    DatePicker("Во сколько", selection: $date, displayedComponents: .hourAndMinute)
                }
            }
        } header: {
            Text("Срок")
        } footer: {
            if dueKind == .lesson, lesson != nil, carryOver, !sharesWithGroup {
                Text("После пары невыполненная задача переедет на следующую по предмету у того же преподавателя.")
            } else if dueKind == .lesson, let lesson, lesson.state != .ok {
                Text(lesson.state == .moved
                     ? "Пару перенесли — срок задачи передвинулся вместе с ней."
                     : "Пару убрали из расписания. Срок остался прежним — выберите новый, если нужно.")
            } else if dueKind == .lesson {
                Text("Срок — начало пары. Если пару перенесут, задача передвинется вместе с ней.")
            }
        }
    }

    @ViewBuilder
    private var lessonRows: some View {
        NavigationLink {
            TaskLessonPickerView(selection: $lesson)
        } label: {
            if let lesson {
                TaskLessonRow(lesson: lesson, showsDay: true)
            } else {
                Text("Выбрать пару")
                    .foregroundStyle(.tint)
            }
        }
        if lesson == nil {
            ForEach(quickLessons, id: \.key) { candidate in
                Button {
                    lesson = candidate
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(candidate.subject)
                                .foregroundStyle(Color(uiColor: .label))
                            Text("\(TaskLessonCatalog.shortDescription(candidate)) · \(candidate.lessonType.rawValue)")
                                .font(.footnote)
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                        }
                    } icon: {
                        Image(systemName: "arrow.forward.circle")
                            .foregroundStyle(.tint)
                    }
                }
            }
        }
    }

    private var quickLessons: [TaskLessonLink] {
        var seen = Set<String>()
        return TaskLessonCatalog.upcoming().filter { candidate in
            seen.insert(TaskLessonKey.subjectKey(candidate.subject)).inserted
        }.prefix(4).map { $0 }
    }

    private var saveTitle: String {
        guard isCreating else { return "Готово" }
        guard sharesWithGroup else { return "Добавить" }
        return groupBoard.isStaff ? "Опубликовать" : "Предложить"
    }

    private var groupSection: some View {
        Section {
            Toggle(groupBoard.isStaff ? "Для всей группы" : "Предложить группе", isOn: $sharesWithGroup.animation())
            if sharesWithGroup {
                Picker("Кому", selection: $groupSubgroup) {
                    Text("Вся группа").tag(0)
                    ForEach(1...4, id: \.self) { number in
                        Text("Подгруппа \(number)").tag(number)
                    }
                }
            }
        } footer: {
            if sharesWithGroup {
                if groupBoard.isStaff, let overview = groupBoard.overview {
                    Text(GroupBoardRules.audienceLine(memberCount: max(0, overview.memberCount - 1), groupName: overview.group?.name) + ".")
                }
            }
        }
    }

    private var existingHomeworkSection: some View {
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

    private func publishToGroup(title: String, notes: String, reminder: TaskReminder) {
        guard let lesson else { return }
        var body = GroupPostBody()
        body.clientId = groupClientID
        body.kind = .homework
        body.title = title
        body.body = .some(notes.isEmpty ? nil : notes)
        body.subgroup = groupSubgroup
        body.lesson = .some(TaskLessonDTO(lesson))
        body.attachmentIds = groupAttachments.attachmentIDs
        isPublishing = true
        Task {
            defer { isPublishing = false }
            do {
                let post = try await groupBoard.create(body)
                HapticManager.shared.notification(.success)
                if post.isPublished, reminder != .none {
                    await store.refresh()
                    if let copy = store.task(forPost: post.id) {
                        store.update(copy.clientID) { $0.reminder = reminder }
                    }
                }
                finish()
            } catch {
                publishError = (error as? LocalizedError)?.errorDescription ?? "Попробуйте ещё раз."
            }
        }
    }

    private var reminderSection: some View {
        Section("Напоминание") {
            Picker("Напомнить", selection: reminderChoice) {
                Text("Нет").tag(ReminderChoice.none)
                if dueKind != .none && !(dueKind == .date && !hasTime) {
                    Text(dueKind == .lesson ? "За час до пары" : "За час").tag(ReminderChoice.hourBefore)
                }
                if dueKind != .none {
                    Text("В день срока, в 9:00").tag(ReminderChoice.morning)
                    Text("Накануне, в 18:00").tag(ReminderChoice.eveningBefore)
                }
                Text("В своё время").tag(ReminderChoice.custom)
            }
            if case .at = reminder {
                DatePicker("Когда", selection: $customReminder, in: Date()...)
            }
        }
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
            switch choice {
            case .none: reminder = .none
            case .hourBefore: reminder = .hourBefore
            case .morning: reminder = .morning
            case .eveningBefore: reminder = .eveningBefore
            case .custom: reminder = .at(customReminder)
            }
        }
    }

    private var due: TaskDue {
        switch dueKind {
        case .none:
            return .none
        case .lesson:
            return lesson.map(TaskDue.lesson) ?? .none
        case .date:
            return hasTime ? .moment(date) : .day(Calendar.currentRu.startOfDay(for: date))
        }
    }

    private var resolvedCarryOver: Bool { carryOver && due.isLesson }

    private var resolvedReminder: TaskReminder {
        if case .at = reminder { return .at(customReminder) }
        return reminder
    }

    private var hasChanges: Bool {
        guard let original else { return !trimmedTitle.isEmpty }
        return original.title != trimmedTitle
            || (original.notes ?? "") != notes
            || original.due != due
            || original.reminder != resolvedReminder
            || original.isCompleted != isCompleted
            || original.carryOver != resolvedCarryOver
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        switch mode {
        case let .edit(clientID):
            guard let task = store.task(clientID) else { return }
            original = task
            title = task.title
            notes = task.notes ?? ""
            isCompleted = task.isCompleted
            reminder = task.reminder
            if case let .at(moment) = task.reminder { customReminder = moment }
            switch task.due {
            case .none:
                dueKind = .none
            case let .day(day):
                dueKind = .date
                date = day
                hasTime = false
            case let .moment(moment):
                dueKind = .date
                date = moment
                hasTime = true
            case let .lesson(link):
                dueKind = .lesson
                lesson = link
            }
            carryOver = task.carryOver
        case let .create(link):
            if let link {
                dueKind = .lesson
                lesson = link
            }
            focusedField = .title
        }
    }

    private func save() {
        let title = trimmedTitle
        guard !title.isEmpty else { return }
        let notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        var reminder = resolvedReminder
        if case .none = due, reminder != .none, reminder.customMoment == nil {
            reminder = .none
        }
        if isCreating, sharesWithGroup, canShareWithGroup {
            publishToGroup(title: title, notes: notes, reminder: reminder)
            if reminder != .none {
                Task { _ = await TaskReminderScheduler.shared.requestAuthorizationIfNeeded() }
            }
            return
        }
        switch mode {
        case .create:
            let task = store.create(
                title: title,
                notes: notes.isEmpty ? nil : notes,
                due: due,
                reminder: reminder,
                carryOver: resolvedCarryOver
            )
            onCreate?(task.clientID)
        case let .edit(clientID):
            let due = self.due
            let isCompleted = self.isCompleted
            let carryOver = resolvedCarryOver
            store.update(clientID) { task in
                task.title = title
                task.notes = notes.isEmpty ? nil : notes
                task.due = due
                task.reminder = reminder
                task.carryOver = carryOver
                if task.isCompleted != isCompleted {
                    task.completedAt = isCompleted ? Date() : nil
                }
            }
        }
        if reminder != .none {
            Task { _ = await TaskReminderScheduler.shared.requestAuthorizationIfNeeded() }
        }
        finish()
    }

    private func finish() {
        if let onFinish {
            onFinish()
        } else {
            dismiss()
        }
    }
}

struct TaskLessonRow: View {
    let lesson: TaskLessonLink
    var showsDay = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if !showsDay {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(lesson.timeStart)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    if !lesson.pairNumber.isEmpty {
                        Text("\(lesson.pairNumber) пара")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 44, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(lesson.subject)
                    .foregroundStyle(.primary)
                Group {
                    if let room = lesson.room, !room.isEmpty {
                        Text("\(Text(lesson.lessonType.rawValue).foregroundStyle(lesson.lessonType.color)) · \(room.formattedRoom)")
                    } else {
                        Text(lesson.lessonType.rawValue)
                            .foregroundStyle(lesson.lessonType.color)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                if showsDay {
                    Text(dayLine)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var dayLine: String {
        let moment = TaskLessonCatalog.shortDescription(lesson)
        return lesson.pairNumber.isEmpty ? moment : "\(moment) · \(lesson.pairNumber) пара"
    }
}

struct TaskLessonPickerView: View {
    @Binding var selection: TaskLessonLink?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var groups: [TaskLessonCatalog.Group] {
        let all = TaskLessonCatalog.upcoming()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = trimmed.isEmpty ? all : all.filter { $0.subject.lowercased().contains(trimmed) }
        return TaskLessonCatalog.grouped(filtered)
    }

    var body: some View {
        List {
            ForEach(groups) { group in
                Section(Formatters.dayTitle(for: group.day)) {
                    ForEach(group.lessons, id: \.key) { lesson in
                        Button {
                            selection = lesson
                            dismiss()
                        } label: {
                            HStack {
                                TaskLessonRow(lesson: lesson)
                                Spacer(minLength: 8)
                                if selection?.key == lesson.key {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                        .fontWeight(.semibold)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay {
            if groups.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView(
                        "Пар впереди нет",
                        systemImage: "calendar",
                        description: Text("Откройте расписание, чтобы загрузить ближайшие недели.")
                    )
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .searchable(text: $query, prompt: "Предмет")
        .navigationTitle("Пара")
        .navigationBarTitleDisplayMode(.inline)
    }
}

@MainActor
enum TaskEditorPresenter {
    static func present(
        from presenter: UIViewController,
        mode: TaskEditorView.Mode,
        onCreate: ((String) -> Void)? = nil
    ) {
        var host: UIHostingController<AnyView>?
        var createdID: String?
        let root = NavigationStack {
            TaskEditorView(
                mode: mode,
                onFinish: {
                    host?.dismiss(animated: true) {
                        if let createdID { onCreate?(createdID) }
                    }
                },
                onCreate: { createdID = $0 }
            )
        }
        let controller = UIHostingController(rootView: AnyView(root))
        host = controller
        controller.modalPresentationStyle = .pageSheet
        if let sheet = controller.sheetPresentationController {
            if case let .edit(clientID) = mode, TasksStore.shared.task(clientID)?.isShared == true {
                sheet.detents = [.medium(), .large()]
            } else {
                sheet.detents = [.large()]
            }
            sheet.prefersGrabberVisible = true
        }
        presenter.present(controller, animated: true)
    }
}
