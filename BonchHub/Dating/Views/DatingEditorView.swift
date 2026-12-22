import SwiftUI

struct DatingEditorView: View {
    nonisolated enum Tab: Hashable, Sendable {
        case edit
        case preview
    }

    @State private var store = DatingStore.shared
    @State private var draft: DatingProfileDraft
    @State private var pager = DatingPagerModel(pages: [Tab.edit, .preview])
    @State private var isSaving = false
    @State private var errorText: String?
    @State private var showsDiscardConfirmation = false
    @Environment(\.dismiss) private var dismiss

    private let original: DatingProfileDraft

    init(initial: DatingProfileDraft) {
        original = initial
        _draft = State(initialValue: initial)
    }

    private var hasChanges: Bool { draft != original }
    private var issues: [DatingRules.Issue] { DatingRules.issues(draft) }

    var body: some View {
        NavigationStack {
            DatingSectionPager(model: pager) { page in
                switch page {
                case .edit: form
                case .preview: preview
                }
            }
            .winterBackground()
            .datingBar(edge: .top) {
                DatingPagerPicker(title: "Режим", model: pager) { page in
                    switch page {
                    case .edit: return "Анкета"
                    case .preview: return "Предпросмотр"
                    }
                }
            }
            .navigationTitle("Редактирование")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DatingCloseButton(isCancel: true) {
                        if hasChanges { showsDiscardConfirmation = true } else { dismiss() }
                    }
                    .confirmationDialog("Отменить изменения?", isPresented: $showsDiscardConfirmation) {
                        Button("Отменить изменения", role: .destructive) { dismiss() }
                        Button("Продолжить редактирование", role: .cancel) { }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    DatingConfirmButton {
                        Task { await save() }
                    }
                    .disabled(!hasChanges || !issues.isEmpty || isSaving)
                }
            }
        }
        .tint(.datingAccent)
        .interactiveDismissDisabled(hasChanges)
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                } else if let issue = issues.first {
                    Label(issue.message, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                section("Фото") {
                    DatingPhotoGrid(photos: $draft.photos)
                }
                section("Что вы ищете") {
                    DatingModesField(modes: $draft.modes)
                }
                if DatingRules.needsGender(draft) {
                    section("Для отношений") {
                        DatingGenderField(gender: $draft.gender, audience: $draft.audience)
                    }
                }
                section("Вопросы") {
                    DatingPromptsField(answers: $draft.answers)
                }
                section("О себе") {
                    DatingAboutField(about: $draft.about)
                }
                section("Интересы") {
                    interestsLink
                }
                section("Возраст") {
                    ageRow
                }
                section("Учёба") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Показывать факультет и курс", isOn: $draft.showsAcademic)
                            .padding(16)
                            .background(DatingMetrics.cardFill, in: .rect(cornerRadius: 20))
                        Text("Берутся из профиля, если привязан личный кабинет и сведения не скрыты.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .animation(.snappy, value: DatingRules.needsGender(draft))
    }

    private var interestsLink: some View {
        NavigationLink {
            ScrollView {
                DatingInterestsField(interestIDs: $draft.interestIDs)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
            .winterBackground()
            .navigationTitle("Интересы")
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing: 12) {
                if draft.interestIDs.isEmpty {
                    Text("Не выбраны")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    DatingFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(draft.interestIDs.compactMap(DatingCatalog.interest)) { interest in
                            DatingInterestChip(interest: interest)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(DatingMetrics.cardFill, in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Интересы, выбрано \(draft.interestIDs.count)")
    }

    private var ageRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("На анкете") {
                if let birthDate = draft.birthDate {
                    Text(DatingFormat.years(DatingRules.age(birth: birthDate, now: Date())))
                }
            }
            .padding(16)
            .background(DatingMetrics.cardFill, in: .rect(cornerRadius: 20))
            Text("Дату рождения после публикации не поменять. Если ошиблись, удалите анкету в настройках и создайте заново.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var preview: some View {
        ScrollView {
            DatingProfileCard(profile: store.preview(of: draft))
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold())
            content()
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.update(draft)
            dismiss()
        } catch {
            errorText = DatingStore.message(for: error)
        }
    }
}
