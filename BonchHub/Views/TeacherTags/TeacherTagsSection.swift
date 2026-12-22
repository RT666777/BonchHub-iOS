import SwiftUI
import UIKit

struct TeacherTagPickerRequest: Identifiable {
    let teacherID: Int
    let teacherName: String
    let voterID: String
    let board: TeacherTagsBoard
    let lessonKind: TeacherTagLessonKind?

    var id: String { "\(teacherID)#\(voterID)" }
}

enum TeacherTagsLensSource: Equatable {
    case selectable
    case lesson(TeacherTagLessonKind?)
}

extension LessonType {
    var teacherTagLessonKind: TeacherTagLessonKind? {
        switch self {
        case .lecture: .lecture
        case .practice, .lab: .practice
        case .credit, .exam, .consultation, .unknown: nil
        }
    }
}

struct TeacherTagsContext: DynamicProperty {
    let teacherID: Int
    let teacherName: String
    let lensSource: TeacherTagsLensSource

    @ObservedObject private var store = TeacherTagsStore.shared
    @AppStorage("isLoggedIn") private var isLoggedIn = false
    @AppStorage("lastUserId") private var lastUserId = ""
    @AppStorage("teacherTags.lessonKind") private var selectedKindRaw = TeacherTagLessonKind.lecture.rawValue
    @State fileprivate var pickerRequest: TeacherTagPickerRequest?
    @State fileprivate var isShowingLoginAlert = false
    @State fileprivate var reportTarget: TeacherTagEntry?
    @State fileprivate var isShowingReportThanks = false
    @State fileprivate var limitNotice: TeacherTagLimitReached?
    @State fileprivate var origin = UUID()

    init(teacherID: Int, teacherName: String, lensSource: TeacherTagsLensSource = .selectable) {
        self.teacherID = teacherID
        self.teacherName = teacherName
        self.lensSource = lensSource
    }

    var selectedKind: TeacherTagLessonKind {
        TeacherTagLessonKind(rawValue: selectedKindRaw) ?? .lecture
    }

    var selectedKindBinding: Binding<TeacherTagLessonKind> {
        Binding(
            get: { selectedKind },
            set: { kind in
                withAnimation(.snappy) { selectedKindRaw = kind.rawValue }
            }
        )
    }

    private var preferredKind: TeacherTagLessonKind? {
        switch lensSource {
        case .selectable: selectedKind
        case .lesson(let kind): kind
        }
    }

    var lens: TeacherTagLessonKind? {
        board?.lens(preferring: preferredKind)
    }

    var showsKindPicker: Bool {
        lensSource == .selectable && board?.snapshot.splitsByLessonKind == true
    }

    var voterID: String? {
        guard isLoggedIn else { return nil }
        let trimmed = lastUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var board: TeacherTagsBoard? {
        store.board(teacherID: teacherID, voterID: voterID)
    }

    var loadKey: TeacherTagsStore.Key {
        TeacherTagsStore.Key(teacherID: teacherID, voterID: voterID)
    }

    func load() async {
        await store.load(teacherID: teacherID, voterID: voterID)
    }

    func toggle(_ entry: TeacherTagEntry) {
        setVote(entry.isVotedByMe ? nil : .agree, for: entry)
    }

    func agreeEverywhere(_ entry: TeacherTagEntry) {
        setVote(.agree, for: entry.viewed(in: nil))
    }

    func setVote(_ vote: TeacherTagVote?, for entry: TeacherTagEntry) {
        guard let voterID else {
            isShowingLoginAlert = true
            return
        }

        var reachedLimit: TeacherTagLimitReached?
        withAnimation(.snappy) {
            reachedLimit = store.setVote(
                vote,
                tagID: entry.id,
                lens: entry.effectiveLens,
                teacherID: teacherID,
                voterID: voterID,
                origin: origin
            )
        }

        if let reachedLimit {
            HapticManager.shared.notification(.warning)
            limitNotice = reachedLimit
        } else {
            HapticManager.shared.selection()
        }
    }

    func delete(_ entry: TeacherTagEntry) {
        guard let voterID else { return }

        withAnimation(.snappy) {
            store.deleteCustomTag(tagID: entry.id, teacherID: teacherID, voterID: voterID, origin: origin)
        }
    }

    func requestReport(_ entry: TeacherTagEntry) {
        guard voterID != nil else {
            isShowingLoginAlert = true
            return
        }
        reportTarget = entry
    }

    fileprivate func report(_ entry: TeacherTagEntry, reason: TeacherTagReportReason) {
        guard let voterID else { return }

        HapticManager.shared.notification(.success)
        withAnimation(.snappy) {
            store.report(tagID: entry.id, reason: reason, teacherID: teacherID, voterID: voterID, origin: origin)
        }
        isShowingReportThanks = true
    }

    func openPicker() {
        guard let voterID else {
            isShowingLoginAlert = true
            return
        }
        guard let board else { return }

        pickerRequest = TeacherTagPickerRequest(
            teacherID: teacherID,
            teacherName: teacherName,
            voterID: voterID,
            board: board,
            lessonKind: lens ?? selectedKind
        )
    }

    fileprivate var pickerBinding: Binding<TeacherTagPickerRequest?> { $pickerRequest }
    fileprivate var limitNoticeBinding: Binding<TeacherTagLimitReached?> { $limitNotice }
    fileprivate var limitNoticeValue: TeacherTagLimitReached? { limitNotice }
    fileprivate var failureMessage: String? {
        store.failure?.origin == origin ? store.failure?.message : nil
    }

    fileprivate func clearFailure() {
        if store.failure?.origin == origin { store.failure = nil }
    }
    fileprivate var loginAlertBinding: Binding<Bool> { $isShowingLoginAlert }
    fileprivate var reportThanksBinding: Binding<Bool> { $isShowingReportThanks }
    fileprivate var reportTargetValue: TeacherTagEntry? { reportTarget }
    fileprivate var isReportDialogPresented: Binding<Bool> {
        Binding(
            get: { reportTarget != nil },
            set: { if !$0 { reportTarget = nil } }
        )
    }
}

private struct TeacherTagsPresentation: ViewModifier {
    let context: TeacherTagsContext

    func body(content: Content) -> some View {
        content
            .task(id: context.loadKey) {
                await context.load()
            }
            .sheet(item: context.pickerBinding) { request in
                TeacherTagPickerView(request: request)
            }
            .confirmationDialog(
                "Пожаловаться на тег «\(context.reportTargetValue?.tag.title ?? "")»",
                isPresented: context.isReportDialogPresented,
                titleVisibility: .visible,
                presenting: context.reportTargetValue
            ) { entry in
                ForEach(TeacherTagReportReason.allCases, id: \.self) { reason in
                    Button(reason.title) {
                        context.report(entry, reason: reason)
                    }
                }
                Button("Отмена", role: .cancel) {}
            } message: { _ in
                Text("Тег сразу пропадёт у вас, а модераторы его проверят. Если тег просто неверен, выберите «Это не так».")
            }
            .alert("Жалоба отправлена", isPresented: context.reportThanksBinding) {
                Button("Понятно", role: .cancel) {}
            } message: {
                Text("Спасибо. Тег скрыт для вас, модераторы его проверят.")
            }
            .alert(
                context.limitNoticeValue?.title ?? "",
                isPresented: Binding(
                    get: { context.limitNoticeValue != nil },
                    set: { if !$0 { context.limitNoticeBinding.wrappedValue = nil } }
                ),
                presenting: context.limitNoticeValue
            ) { limit in
                if case .agree = limit {
                    Button("Изменить отметки") {
                        context.openPicker()
                    }
                }
                Button("Понятно", role: .cancel) {}
            } message: { limit in
                Text(limit.message)
            }
            .alert(
                "Не удалось сохранить",
                isPresented: Binding(
                    get: { context.failureMessage != nil },
                    set: { if !$0 { context.clearFailure() } }
                ),
                presenting: context.failureMessage
            ) { _ in
                Button("Понятно", role: .cancel) {}
            } message: { message in
                Text(message)
            }
            .alert("Нужен вход в аккаунт", isPresented: context.loginAlertBinding) {
                Button("Понятно", role: .cancel) {}
            } message: {
                Text("Чтобы отмечать теги, войдите в профиль через приложение.")
            }
    }
}

extension View {
    func teacherTagsPresentation(_ context: TeacherTagsContext) -> some View {
        modifier(TeacherTagsPresentation(context: context))
    }
}

struct TeacherTagVoteMenuItems: View {
    let entry: TeacherTagEntry
    let context: TeacherTagsContext

    var body: some View {
        Section(entry.votesSummary) {
            Toggle(isOn: voteBinding(.agree)) {
                Label(entry.effectiveLens.map { "Согласен \($0.locative)" } ?? "Согласен", systemImage: "hand.thumbsup")
            }
            Toggle(isOn: voteBinding(.disagree)) {
                Label(entry.effectiveLens.map { "Не так \($0.locative)" } ?? "Это не так", systemImage: "hand.thumbsdown")
            }
            if entry.effectiveLens != nil, entry.vote != .both(.agree) {
                Button {
                    context.agreeEverywhere(entry)
                } label: {
                    Label("Согласен для всех пар", systemImage: "hand.thumbsup.circle")
                }
            }
        }

        if entry.isReportable {
            Section {
                Button(role: .destructive) {
                    context.requestReport(entry)
                } label: {
                    Label("Пожаловаться", systemImage: "exclamationmark.bubble")
                }
            }
        }
    }

    private func voteBinding(_ vote: TeacherTagVote) -> Binding<Bool> {
        Binding(
            get: { entry.myVote == vote },
            set: { context.setVote($0 ? vote : nil, for: entry) }
        )
    }
}

extension View {
    func teacherTagAccessibilityActions(_ entry: TeacherTagEntry, context: TeacherTagsContext) -> some View {
        self
            .accessibilityAction(named: entry.isDisagreedByMe ? "Снять «Это не так»" : "Это не так") {
                context.setVote(entry.isDisagreedByMe ? nil : .disagree, for: entry)
            }
            .accessibilityAction(named: "Пожаловаться") {
                if entry.isReportable { context.requestReport(entry) }
            }
    }
}

struct TeacherTagEntryButton: View {
    let entry: TeacherTagEntry
    let context: TeacherTagsContext

    var body: some View {
        if entry.tag.isPendingReview {
            Menu {
                Section("Видно только вам, пока тег на проверке") {
                    Button("Удалить тег", systemImage: "trash", role: .destructive) {
                        context.delete(entry)
                    }
                }
            } label: {
                chip
            }
            .menuStyle(.button)
            .buttonStyle(TeacherTagChipButtonStyle())
            .accessibilityLabel(entry.tag.title)
            .accessibilityValue(entry.accessibilityValue)
        } else {
            Button {
                context.toggle(entry)
            } label: {
                chip
            }
            .buttonStyle(TeacherTagChipButtonStyle())
            .contextMenu {
                TeacherTagVoteMenuItems(entry: entry, context: context)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.tag.title)
            .accessibilityValue(entry.accessibilityValue)
            .accessibilityHint(entry.isVotedByMe ? "Снять отметку" : "Отметить, что согласны")
            .accessibilityAddTraits(entry.isVotedByMe ? [.isButton, .isSelected] : .isButton)
            .teacherTagAccessibilityActions(entry, context: context)
        }
    }

    private var chip: some View {
        TeacherTagChip(
            title: entry.tag.title,
            category: entry.tag.category,
            count: entry.agreeCount,
            isSelected: entry.isVotedByMe,
            isDisputed: entry.isDisagreedByMe,
            isPendingReview: entry.tag.isPendingReview
        )
    }
}

struct TeacherTagsSection: View {
    private var context: TeacherTagsContext

    init(teacherID: Int, teacherName: String) {
        context = TeacherTagsContext(teacherID: teacherID, teacherName: teacherName, lensSource: .selectable)
    }

    var body: some View {
        let board = context.board
        let lens = context.lens

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Как проходят пары")
                    .font(.headline)

                Spacer(minLength: 8)

                if let board, board.hasMoreThanProminent(in: lens) {
                    let count = board.listedEntries(in: lens).count
                    NavigationLink {
                        TeacherTagsListView(teacherID: context.teacherID, teacherName: context.teacherName)
                    } label: {
                        Text("Все \(count)")
                            .font(.subheadline)
                            .contentTransition(.numericText(value: Double(count)))
                    }
                    .accessibilityLabel("Все теги, \(count)")
                }
            }
            .padding(.horizontal, 4)

            Group {
                if let board {
                    content(board)
                } else {
                    placeholder
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )
        }
        .teacherTagsPresentation(context)
    }

    @ViewBuilder
    private func content(_ board: TeacherTagsBoard) -> some View {
        let lens = context.lens
        let entries = board.prominentEntries(in: lens)

        VStack(alignment: .leading, spacing: 12) {
            if context.showsKindPicker {
                TeacherTagKindPicker(selection: context.selectedKindBinding)
            }

            if entries.isEmpty {
                Text(emptyText(lens))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                addButton
            } else {
                TagFlowLayout {
                    ForEach(entries) { entry in
                        TeacherTagEntryButton(entry: entry, context: context)
                    }
                    addButton
                }

                if board.snapshot.myVotes.isEmpty {
                    Text(lens == nil
                         ? "Нажмите на тег, если согласны. Удерживайте — если это не так."
                         : "Нажмите на тег, если согласны — для \(lens == .lecture ? "лекций" : "практик"). Удерживайте — если это не так.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func emptyText(_ lens: TeacherTagLessonKind?) -> String {
        switch lens {
        case .lecture: "Подскажите, как проходят лекции: отмечает ли преподаватель, можно ли с ноутбуком."
        case .practice: "Подскажите, как проходят практики: отмечает ли преподаватель, проверяет ли задания."
        case nil: "Подскажите, как проходят пары: отмечает ли преподаватель, проверяет ли задания."
        }
    }

    private var addButton: some View {
        Button {
            context.openPicker()
        } label: {
            TeacherTagAddChip(title: "Отметить")
        }
        .buttonStyle(TeacherTagChipButtonStyle())
        .accessibilityLabel("Отметить теги")
    }

    private var placeholder: some View {
        TagFlowLayout {
            ForEach(["Отмечает лично", "Проверяет ДЗ", "Отметить"], id: \.self) { title in
                TeacherTagChip(title: title, category: .attendance, count: 10, isSelected: false)
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

struct TeacherTagsInlineRow: View {
    private static let limit = 4

    private var context: TeacherTagsContext

    init(teacherID: Int, teacherName: String, lessonKind: TeacherTagLessonKind?) {
        context = TeacherTagsContext(teacherID: teacherID, teacherName: teacherName, lensSource: .lesson(lessonKind))
    }

    var body: some View {
        Group {
            if let board = context.board {
                let lens = context.lens
                let entries = board.prominentEntries(in: lens).prefix(Self.limit)

                VStack(alignment: .leading, spacing: 6) {
                    if let lens {
                        Text(lens == .lecture ? "На лекциях" : "На практиках")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }

                    TagFlowLayout {
                        ForEach(entries) { entry in
                            TeacherTagEntryButton(entry: entry, context: context)
                        }

                        Button {
                            context.openPicker()
                        } label: {
                            TeacherTagAddChip(title: entries.isEmpty ? "Добавить тег" : nil)
                        }
                        .buttonStyle(TeacherTagChipButtonStyle())
                        .accessibilityLabel("Отметить теги преподавателя")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Color.clear
                    .frame(height: 0)
            }
        }
        .teacherTagsPresentation(context)
    }
}

struct TeacherTagKindPicker: View {
    @Binding var selection: TeacherTagLessonKind

    var body: some View {
        Picker("Пары", selection: $selection) {
            ForEach(TeacherTagLessonKind.allCases, id: \.self) { kind in
                Text(kind.title).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Теги для")
    }
}
