import SwiftUI
import UIKit

struct TeacherTagPickerView: View {
    let request: TeacherTagPickerRequest

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<TeacherTagAgreement>
    @State private var kind: TeacherTagLessonKind
    @State private var drafts: [String] = []
    @State private var query = ""
    @State private var isConfirmingDiscard = false
    @State private var isCommitting = false
    @State private var commitFailure: CommitFailure?

    private let initialSelection: Set<TeacherTagAgreement>
    private let splits: Bool
    private let tags: [TeacherTag]
    private let limits: TeacherTagLimits
    private let authoredIDs: Set<String>

    init(request: TeacherTagPickerRequest) {
        self.request = request
        let snapshot = request.board.snapshot
        let mine = snapshot.myAgreements
        initialSelection = mine
        _selection = State(initialValue: mine)
        _kind = State(initialValue: request.lessonKind ?? .lecture)
        splits = snapshot.splitsByLessonKind
        tags = request.board.entries(in: snapshot.lens(preferring: request.lessonKind)).map(\.tag)
        limits = snapshot.limits
        authoredIDs = Set(snapshot.entries.lazy.filter(\.isAuthoredByMe).map(\.id))
    }

    private var hasChanges: Bool {
        selection != initialSelection || !drafts.isEmpty
    }

    private var pool: [TeacherTag] {
        tags + drafts.map { title in
            TeacherTag(
                id: TeacherTagCatalog.customTagID(forTitle: title),
                title: title,
                category: .custom,
                visibility: .pendingReview
            )
        }
    }

    private var agreeCount: Int { Set(selection.map(\.tagID)).count + drafts.count }
    private var isAtAgreeLimit: Bool { agreeCount >= limits.maxAgree }

    private var customTagCount: Int {
        let kept = tags.filter { authoredIDs.contains($0.id) && (!$0.isPendingReview || isAgreedAnywhere($0)) }
        return kept.count + drafts.count
    }

    var body: some View {
        NavigationStack {
            List {
                if splits {
                    kindSection
                }

                if TeacherTagTitle.cleaned(query).isEmpty {
                    browseSections
                } else {
                    searchSections
                }
            }
            .listStyle(.insetGrouped)
            .disabled(isCommitting)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Найти или создать тег"
            )
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("Теги")
                            .font(.headline)
                        Text(request.teacherName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                DismissToolbarItem(.cancel, besidePrimaryAction: true) {
                    if hasChanges {
                        isConfirmingDiscard = true
                    } else {
                        dismiss()
                    }
                }
                if isCommitting {
                    ToolbarItem(placement: .confirmationAction) {
                        ProgressView()
                            .accessibilityLabel("Сохраняется")
                    }
                } else {
                    DoneToolbarItem {
                        commit()
                    }
                }
                ToolbarItem(placement: .status) {
                    counter
                }
            }
            .confirmationDialog(
                "Отменить изменения?",
                isPresented: $isConfirmingDiscard,
                titleVisibility: .visible
            ) {
                Button("Отменить изменения", role: .destructive) {
                    dismiss()
                }
                Button("Продолжить выбор", role: .cancel) {}
            }
            .alert(
                commitFailure?.title ?? "",
                isPresented: Binding(get: { commitFailure != nil }, set: { if !$0 { commitFailure = nil } }),
                presenting: commitFailure
            ) { _ in
                Button("Понятно", role: .cancel) {}
            } message: { failure in
                Text(failure.message)
            }
        }
        .interactiveDismissDisabled(hasChanges || isCommitting)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var counter: some View {
        Text(isAtAgreeLimit ? "Отмечено \(agreeCount) из \(limits.maxAgree) — это максимум" : "Отмечено \(agreeCount) из \(limits.maxAgree)")
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .contentTransition(.numericText(value: Double(agreeCount)))
            .animation(.snappy, value: agreeCount)
    }

    private var kindSection: some View {
        Section {
            TeacherTagKindPicker(selection: $kind.animation(.snappy))
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        } footer: {
            Text("Посещаемость, задания и порядок на паре отмечаются отдельно для лекций и практик, остальное — сразу для всех пар.")
        }
    }

    @ViewBuilder
    private var browseSections: some View {
        ForEach(TeacherTagCategory.allCases.filter { $0 != .custom }, id: \.self) { category in
            let categoryTags = tags.filter { $0.category == category }

            if !categoryTags.isEmpty {
                Section {
                    chips(categoryTags)
                } header: {
                    header(for: category)
                }
            }
        }

        let customTags = pool.filter { $0.category == .custom }

        Section {
            if customTags.isEmpty {
                Text("Не нашли нужного? Начните вводить в поиске — тег можно будет создать.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                chips(customTags)
            }
        } header: {
            header(for: .custom)
        } footer: {
            Text("Свой тег сразу виден вам, остальным — после проверки. Своих у преподавателя — не больше \(RussianPlural.counted(limits.maxCustomTags, "тега", "тегов", "тегов")).")
        }
    }

    @ViewBuilder
    private var searchSections: some View {
        let result = TeacherTagMatcher.search(query, in: pool)

        if !result.matches.isEmpty {
            Section("Похожие") {
                ForEach(result.matches) { tag in
                    searchRow(tag)
                }
            }
        }

        if result.exactMatch == nil {
            createSection
        }
    }

    private func header(for category: TeacherTagCategory) -> some View {
        Label {
            Text(category.title)
        } icon: {
            Image(systemName: category.systemImage)
                .foregroundStyle(category.tint)
        }
    }

    private func chips(_ sectionTags: [TeacherTag]) -> some View {
        TagFlowLayout {
            ForEach(sectionTags) { tag in
                let isSelected = isSelected(tag)

                Button {
                    toggle(tag)
                } label: {
                    TeacherTagChip(
                        title: tag.title,
                        isSelected: isSelected,
                        isPendingReview: tag.isPendingReview
                    )
                }
                .buttonStyle(TeacherTagChipButtonStyle())
                .disabled(!canSelect(tag))
                .accessibilityLabel(tag.title)
                .accessibilityValue(accessibilityValue(tag))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.vertical, 6)
    }

    private func searchRow(_ tag: TeacherTag) -> some View {
        let isSelected = isSelected(tag)

        return Button {
            toggle(tag)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: tag.isPendingReview ? "clock" : tag.category.systemImage)
                    .foregroundStyle(tag.isPendingReview ? AnyShapeStyle(.secondary) : AnyShapeStyle(tag.category.tint))
                    .frame(width: 24)

                Text(tag.title)
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSelect(tag))
        .accessibilityValue(accessibilityValue(tag))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var creationLimit: TeacherTagLimitReached? {
        if customTagCount >= limits.maxCustomTags { return .customTags(limits.maxCustomTags) }
        if isAtAgreeLimit { return .agree(limits.maxAgree) }
        return nil
    }

    @ViewBuilder
    private var createSection: some View {
        let validation = TeacherTagTitle.validate(query)
        let length = TeacherTagTitle.cleaned(query).count
        let limit = creationLimit

        Section {
            switch validation {
            case .success(let title) where limit == nil:
                Button {
                    create(title)
                } label: {
                    createLabel(title: "Создать «\(title)»", length: length, isEnabled: true)
                }
            case .success, .failure:
                createLabel(title: "Создать тег", length: length, isEnabled: false)
            }
        } footer: {
            switch validation {
            case .success where limit != nil:
                Text(limit.map(creationLimitText) ?? "")
            case .success, .failure(.tooShort):
                Text("Свой тег сразу виден вам, остальным — после проверки. Только о том, как проходят пары: без имён и оценок.")
            case .failure(let problem):
                Text(problem.message)
                    .foregroundStyle(.red)
            }
        }
    }

    private func creationLimitText(_ limit: TeacherTagLimitReached) -> String {
        switch limit {
        case .customTags:
            "\(limit.title). Снимите отметку со своего тега на проверке, чтобы предложить другой."
        case .agree, .disagree:
            "\(limit.title) у преподавателя. Снимите отметку с другого тега, чтобы создать свой."
        }
    }

    private func createLabel(title: String, length: Int, isEnabled: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(isEnabled ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                .frame(width: 24)

            Text(title)
                .foregroundStyle(isEnabled ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .lineLimit(2)

            Spacer(minLength: 8)

            if length >= TeacherTagTitle.counterThreshold {
                Text("\(length)/\(TeacherTagTitle.maxLength)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(length > TeacherTagTitle.maxLength ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
                    .accessibilityLabel("\(length) из \(TeacherTagTitle.maxLength) символов")
            }
        }
        .contentShape(Rectangle())
    }

    private func lens(for tag: TeacherTag) -> TeacherTagLessonKind? {
        splits && tag.splitsByLessonKind ? kind : nil
    }

    private func affectedAgreements(_ tag: TeacherTag) -> [TeacherTagAgreement] {
        lens(for: tag).map { [TeacherTagAgreement(tagID: tag.id, kind: $0)] } ?? TeacherTagAgreement.both(tag.id)
    }

    private func isDraft(_ tag: TeacherTag) -> Bool {
        drafts.contains { TeacherTagCatalog.customTagID(forTitle: $0) == tag.id }
    }

    private func isAgreedAnywhere(_ tag: TeacherTag) -> Bool {
        selection.contains { $0.tagID == tag.id }
    }

    private func isSelected(_ tag: TeacherTag) -> Bool {
        if isDraft(tag) { return true }
        if let lens = lens(for: tag) {
            return selection.contains(TeacherTagAgreement(tagID: tag.id, kind: lens))
        }
        return isAgreedAnywhere(tag)
    }

    private func canSelect(_ tag: TeacherTag) -> Bool {
        isSelected(tag) || !isAtAgreeLimit || isAgreedAnywhere(tag)
    }

    private func accessibilityValue(_ tag: TeacherTag) -> String {
        if tag.isPendingReview { return "Свой тег, на проверке" }
        guard let lens = lens(for: tag) else { return "" }
        let other: TeacherTagLessonKind = lens == .lecture ? .practice : .lecture
        let isOtherAgreed = selection.contains(TeacherTagAgreement(tagID: tag.id, kind: other))
        return isOtherAgreed ? "Для \(lens == .lecture ? "лекций" : "практик"), отмечен \(other.locative)" : "Для \(lens == .lecture ? "лекций" : "практик")"
    }

    private func toggle(_ tag: TeacherTag) {
        HapticManager.shared.selection()

        if let draftIndex = drafts.firstIndex(where: { TeacherTagCatalog.customTagID(forTitle: $0) == tag.id }) {
            drafts.remove(at: draftIndex)
        } else if isSelected(tag) {
            selection.subtract(affectedAgreements(tag))
        } else if canSelect(tag) {
            selection.formUnion(affectedAgreements(tag))
        }
    }

    private func create(_ title: String) {
        HapticManager.shared.selection()
        drafts.append(title)
        query = ""
    }

    private func commit() {
        guard hasChanges else {
            dismiss()
            return
        }

        isCommitting = true
        Task {
            defer { isCommitting = false }
            do {
                try await TeacherTagsStore.shared.commitSelection(
                    agreements: selection,
                    newCustomTitles: drafts,
                    teacherID: request.teacherID,
                    voterID: request.voterID
                )
                HapticManager.shared.notification(.success)
                dismiss()
            } catch where error.isShownAsRateLimitAlert {
                HapticManager.shared.notification(.error)
            } catch where !error.isCancellation {
                HapticManager.shared.notification(.error)
                commitFailure = CommitFailure(error)
            } catch {}
        }
    }
}

private struct CommitFailure {
    let title: String
    let message: String

    init(_ error: Error) {
        if case .limitReached(let limit) = error as? TeacherTagsRepositoryError {
            title = limit.title
            message = limit.message
        } else {
            title = "Не удалось сохранить"
            message = error.localizedDescription
        }
    }
}
