import Combine
import SwiftUI
import UIKit

struct FeedComposerView: View {
    let store: FeedStore

    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft: FeedComposerDraft
    @State private var isPublishing = false
    @State private var errorMessage: String?
    @State private var isConfirmingClose = false
    @FocusState private var isTextFocused: Bool

    init(store: FeedStore, editing: FeedPost? = nil) {
        self.store = store
        if let editing {
            _draft = StateObject(wrappedValue: FeedComposerDraft(editing: editing))
            return
        }
        _draft = StateObject(wrappedValue: {
            defer { store.composerDraft = nil }
            if let postponed = store.composerDraft { return postponed }
            let draft = FeedComposerDraft()
            draft.text = TextDrafts.text(for: Self.textDraftKey)
            return draft
        }())
    }

    private static var textDraftKey: TextDrafts.Key? { TextDrafts.key("feedPost.new") }

    private var isEditing: Bool { draft.editedPost != nil }

    var body: some View {
        NavigationStack {
            Form {
                FeedComposerBodySection(draft: draft, author: store.me, focus: $isTextFocused)

                if isEditing {
                    if draft.editedPost?.poll != nil || draft.editedPost?.lesson != nil {
                        Section {
                        } footer: {
                            Text("Опрос и пару после публикации не изменить — только текст и фото.")
                        }
                    }
                } else {
                Section {
                    Picker("Кто увидит", selection: $draft.audience) {
                        ForEach(FeedAudience.allCases) { audience in
                            Label(audience.title, systemImage: audience.symbol).tag(audience)
                        }
                    } currentValueLabel: {
                        Label {
                            Text(draft.audience.title)
                        } icon: {
                            Image(uiImage: UIImage(
                                systemName: draft.audience.symbol,
                                withConfiguration: UIImage.SymbolConfiguration(textStyle: .body, scale: .small)
                            ) ?? UIImage())
                        }
                    }
                    Picker("Кто может отвечать", selection: $draft.replyPolicy) {
                        ForEach(FeedReplyPolicy.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Публикация")
                } footer: {
                    if draft.audience == .group {
                        Text("Запись увидят только одногруппники — по группе из личного кабинета.")
                    }
                }
                }

                if let errorMessage = errorMessage ?? draft.photoErrorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .composerBar {
                FeedComposerAttachmentBar(draft: draft, focus: $isTextFocused)
            }
            .navigationTitle(isEditing ? "Изменить запись" : "Новая запись")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft.text) { _, newValue in
                guard !isEditing else { return }
                TextDrafts.save(newValue, for: Self.textDraftKey)
            }
            .toolbar {
                DismissToolbarItem(.cancel, besidePrimaryAction: true) {
                    if isEditing ? !draft.hasEdits : draft.isEmpty {
                        dismiss()
                    } else {
                        isConfirmingClose = true
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    publishButton
                }
            }
            .confirmationDialog(
                isEditing ? "Не сохранять изменения?" : "Сохранить черновик?",
                isPresented: $isConfirmingClose,
                titleVisibility: .visible
            ) {
                if isEditing {
                    Button("Не сохранять", role: .destructive) {
                        dismiss()
                    }
                } else {
                    Button("Сохранить черновик") {
                        store.composerDraft = draft
                        dismiss()
                    }
                    Button("Удалить черновик", role: .destructive) {
                        draft.photos.discard()
                        TextDrafts.clear(Self.textDraftKey)
                        dismiss()
                    }
                }
                Button("Продолжить", role: .cancel) {}
            } message: {
                if !isEditing {
                    Text("Сохранённый черновик откроется при следующей записи.")
                }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                isTextFocused = true
            }
        }
        .interactiveDismissDisabled(isEditing ? draft.hasEdits : !draft.isEmpty)
    }

    private var canPublish: Bool {
        guard draft.isValid, !isPublishing else { return false }
        if let post = draft.editedPost {
            return draft.hasEdits && (!draft.isEmpty || post.poll != nil || post.lesson != nil)
        }
        return !draft.isEmpty
    }

    @ViewBuilder
    private var publishButton: some View {
        let button = Button {
            Task { await publish() }
        } label: {
            if isPublishing {
                ProgressView()
                    .tint(.white)
            } else {
                Image(systemName: isEditing ? "checkmark" : "arrow.up")
                    .fontWeight(.semibold)
                    .foregroundStyle(canPublish ? Color.white : Color.secondary)
            }
        }
        .accessibilityLabel(isPublishing ? "Публикуется" : isEditing ? "Сохранить" : "Опубликовать")
        .disabled(!canPublish)
        if #available(iOS 26.0, *) {
            if canPublish || isPublishing {
                button.buttonStyle(.glassProminent)
            } else {
                button
            }
        } else {
            button.fontWeight(.semibold)
        }
    }

    private func send() async throws {
        if let post = draft.editedPost {
            let edited = try await draft.finished()
            try await store.edit(postID: post.id, text: edited.text, media: edited.photos)
        } else {
            try await store.publish(draft.finished())
        }
    }

    private func publish() async {
        isPublishing = true
        errorMessage = nil
        draft.photoErrorMessage = nil
        defer { isPublishing = false }
        do {
            do {
                try await send()
            } catch FeedError.photoUnavailable {
                draft.photos.invalidateUploads()
                try await send()
            }
            if !isEditing {
                TextDrafts.clear(Self.textDraftKey)
            }
            dismiss()
        } catch {
            guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
            errorMessage = error.localizedDescription
        }
    }
}

enum FeedPollDuration: String, CaseIterable, Identifiable {
    case day, threeDays, week

    var id: Self { self }

    var title: String {
        switch self {
        case .day: "Сутки"
        case .threeDays: "3 дня"
        case .week: "Неделя"
        }
    }
}

@MainActor
final class FeedComposerDraft: ObservableObject {
    @Published var text = ""
    @Published var poll: [String]?
    @Published var pollDuration: FeedPollDuration = .day
    @Published var lesson: FeedLessonRef?
    @Published var audience: FeedAudience = .everyone
    @Published var replyPolicy: FeedReplyPolicy = .everyone
    @Published var photoErrorMessage: String?
    let photos: PostPhotoAttachments
    let editedPost: FeedPost?
    private let clientPostID = UUID().uuidString
    let photoPicker = PhotoAttachmentPicker()

    static let textLimit = 500
    static let maxPollOptions = 4

    private var photosSubscription: AnyCancellable?

    init(editing post: FeedPost? = nil) {
        editedPost = post
        text = post?.body ?? ""
        photos = PostPhotoAttachments(
            photos: post?.photos ?? [],
            uploader: FeedBackendFactory.make(),
            videoScope: DemoModeStore.isEnabled ? nil : .feed
        )
        photosSubscription = photos.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
        connectPhotoPicker()
    }

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool {
        trimmedText.isEmpty && photos.isEmpty && poll == nil && lesson == nil
    }

    var remainingCharacters: Int { Self.textLimit - text.count }

    var hasEdits: Bool {
        guard let post = editedPost else { return !isEmpty }
        return trimmedText != post.body || photos.hasChanges
    }

    private var pollTitles: [String] {
        (poll ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var isValid: Bool {
        remainingCharacters >= 0 && (poll == nil || pollTitles.count >= 2)
    }

    func finished() async throws -> FeedDraft {
        _ = try await photos.uploadedPhotoIDs()
        let ready = photos.items.compactMap { item -> PostPhoto? in
            guard case let .ready(photo) = item.state else { return nil }
            return photo
        }
        return FeedDraft(
            text: trimmedText,
            photos: ready,
            pollOptions: poll == nil ? nil : pollTitles,
            pollDuration: pollDuration,
            lesson: lesson,
            audience: audience,
            replyPolicy: replyPolicy,
            clientPostID: clientPostID
        )
    }

    func presentPhotoPicker(fromCamera: Bool) {
        guard let presenter = UserProfilePresenter.topViewController() else { return }
        if fromCamera {
            photoPicker.presentCamera(from: presenter)
        } else {
            photoPicker.selectionLimit = photos.remainingSlots
            photoPicker.presentLibrary(from: presenter)
        }
    }

    private func connectPhotoPicker() {
        let photos = photos
        photoPicker.allowsVideos = !DemoModeStore.isEnabled
        photoPicker.onPickedVideo = { source in
            withAnimation(.smooth) { photos.addVideo(source: source) }
        }
        photoPicker.onPreparing = { [weak self] count in
            withAnimation(.smooth) {
                self?.photoErrorMessage = nil
                photos.beginPreparing(count: count)
            }
        }
        photoPicker.onPicked = { prepared in
            withAnimation(.smooth) { photos.add(prepared) }
        }
        photoPicker.onFailure = { [weak self] message in
            withAnimation(.smooth) {
                photos.failPreparing()
                self?.photoErrorMessage = message
            }
        }
    }
}

private struct FeedComposerBodySection: View {
    @ObservedObject var draft: FeedComposerDraft
    let author: FeedAuthor
    var focus: FocusState<Bool>.Binding

    @StateObject private var photoGallery = PhotoGalleryPresentation()

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: FeedMetrics.columnSpacing) {
                AvatarView(url: author.avatarURL, name: author.name, size: FeedMetrics.avatarSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(author.name)
                        .font(.subheadline.weight(.semibold))
                    TextField("Что нового?", text: $draft.text, axis: .vertical)
                        .lineLimit(1...)
                        .focused(focus)
                }
            }
            .padding(.vertical, 4)

            if !draft.photos.isEmpty {
                PostPhotoStrip(
                    attachments: draft.photos,
                    gallery: photoGallery,
                    onPickLibrary: { presenter in
                        draft.photoPicker.selectionLimit = draft.photos.remainingSlots
                        draft.photoPicker.presentLibrary(from: presenter)
                    },
                    onPickCamera: { presenter in
                        draft.photoPicker.presentCamera(from: presenter)
                    }
                )
                .listRowInsets(EdgeInsets(top: 12, leading: FeedMetrics.textLeading, bottom: 12, trailing: 16))
                .listRowSeparator(.hidden)
                .photoGallery(photoGallery, photos: draft.photos.items.compactMap(\.galleryPhoto))
            }

            if let lesson = draft.lesson {
                FeedLessonCard(lesson: lesson) {
                    withAnimation(.smooth) { draft.lesson = nil }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .listRowSeparator(.hidden)
            }
        } footer: {
            if draft.remainingCharacters < 0 {
                Text("Длиннее \(FeedComposerDraft.textLimit) символов не опубликовать — продолжение можно дописать ответом.")
                    .foregroundStyle(.red)
            }
        }

        if let options = draft.poll {
            Section {
                ForEach(options.indices, id: \.self) { optionIndex in
                    pollOptionRow(optionIndex, count: options.count)
                }
                if options.count < FeedComposerDraft.maxPollOptions {
                    Button {
                        withAnimation(.smooth) { draft.poll?.append("") }
                    } label: {
                        Label("Добавить вариант", systemImage: "plus")
                    }
                }
                Picker("Срок", selection: $draft.pollDuration) {
                    ForEach(FeedPollDuration.allCases) { Text($0.title).tag($0) }
                }
                Button("Убрать опрос", role: .destructive) {
                    withAnimation(.smooth) { draft.poll = nil }
                }
            } header: {
                Text("Опрос")
            } footer: {
                Text("Нужно хотя бы два варианта. Голосуют один раз, голос можно отменить.")
            }
        }
    }

    private func pollOptionRow(_ optionIndex: Int, count: Int) -> some View {
        HStack {
            TextField("Вариант \(optionIndex + 1)", text: Binding(
                get: { draft.poll?.indices.contains(optionIndex) == true ? draft.poll?[optionIndex] ?? "" : "" },
                set: { if draft.poll?.indices.contains(optionIndex) == true { draft.poll?[optionIndex] = $0 } }
            ))
            if count > 2 {
                Button {
                    withAnimation(.smooth) { _ = draft.poll?.remove(at: optionIndex) }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .symbolRenderingMode(.multicolor)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Убрать вариант")
            }
        }
    }
}

private struct FeedComposerAttachmentBar: View {
    @ObservedObject var draft: FeedComposerDraft
    var focus: FocusState<Bool>.Binding

    private static let height: CGFloat = 48

    var body: some View {
        FeedGlassGroup {
            HStack(alignment: .center) {
                buttons
                    .feedGlass(in: Capsule())
                Spacer(minLength: 8)
                if draft.remainingCharacters < FeedComposerDraft.textLimit {
                    FeedCharacterCounter(remaining: draft.remainingCharacters, limit: FeedComposerDraft.textLimit)
                        .frame(width: Self.height, height: Self.height)
                        .feedGlass(in: Circle())
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: draft.remainingCharacters < FeedComposerDraft.textLimit)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            Button {
                draft.presentPhotoPicker(fromCamera: false)
            } label: {
                icon("photo")
            }
            .disabled(draft.photos.remainingSlots == 0)
            .accessibilityLabel("Фото или видео")

            if PhotoAttachmentPicker.isCameraAvailable {
                Button {
                    draft.presentPhotoPicker(fromCamera: true)
                } label: {
                    icon("camera")
                }
                .disabled(draft.photos.remainingSlots == 0)
                .accessibilityLabel("Снять фото или видео")
            }

            if draft.editedPost == nil {
                Button {
                    withAnimation(.smooth) { draft.poll = ["", ""] }
                    focus.wrappedValue = false
                } label: {
                    icon("list.bullet")
                }
                .disabled(draft.poll != nil)
                .accessibilityLabel("Опрос")

                Menu {
                    let lessons = FeedLessonCatalog.upcoming()
                    Section(lessons.isEmpty ? "Откройте расписание, чтобы выбрать пару" : "Ближайшие пары") {
                        ForEach(lessons, id: \.self) { lesson in
                            Button {
                                withAnimation(.smooth) { draft.lesson = lesson }
                            } label: {
                                Text(lesson.subject)
                                Text([lesson.when, lesson.room.isEmpty ? "" : "ауд. \(lesson.room)"].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                        }
                    }
                } label: {
                    icon("calendar")
                }
                .accessibilityLabel(draft.lesson == nil ? "Пара из расписания" : "Заменить пару")
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .padding(.horizontal, 6)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 19, weight: .regular))
            .frame(width: 46, height: Self.height)
            .contentShape(Rectangle())
    }
}

private struct FeedCharacterCounter: View {
    let remaining: Int
    let limit: Int

    private static let warningThreshold = 20

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color(UIColor.systemFill), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: min(1, Double(limit - remaining) / Double(limit)))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if remaining <= Self.warningThreshold {
                Text("\(remaining)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(remaining < 0 ? Color.red : Color.secondary)
                    .contentTransition(.numericText(value: Double(remaining)))
            }
        }
        .frame(width: remaining <= Self.warningThreshold ? 28 : 22, height: remaining <= Self.warningThreshold ? 28 : 22)
        .animation(.snappy, value: remaining)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(remaining < 0 ? "Лишних символов: \(-remaining)" : "Осталось символов: \(remaining)")
    }

    private var tint: Color {
        if remaining < 0 { return .red }
        if remaining <= Self.warningThreshold { return .orange }
        return .accentColor
    }
}

private struct FeedGlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 12) { content }
        } else {
            content
        }
    }
}

private extension View {
    @ViewBuilder
    func feedGlass(in shape: some Shape) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}

private extension View {
    @ViewBuilder
    func composerBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0, content: bar)
        }
    }
}

@MainActor
enum FeedLessonCatalog {
    static let limit = 8

    static func upcoming(now: Date = .now) -> [FeedLessonRef] {
        let lessons = TaskLessonCatalog.upcoming(from: now).prefix(limit).map { lesson in
            FeedLessonRef(
                subject: lesson.subject,
                kind: lesson.type,
                when: "\(dayFormatter.string(from: lesson.day)), \(lesson.timeStart)",
                room: lesson.room ?? ""
            )
        }
        if lessons.isEmpty, DemoModeStore.isEnabled {
            return FeedMockData.lessons
        }
        return lessons
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Formatters.ruLocale
        formatter.dateFormat = "EE, d MMM"
        return formatter
    }()
}
