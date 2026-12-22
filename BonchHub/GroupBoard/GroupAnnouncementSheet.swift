import SwiftUI

struct GroupAnnouncementSheet: View {
    let postID: Int
    let fallback: GroupPost?
    var onOpenDay: ((Date) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var editedPost: GroupPost?
    @State private var reportContext: ReportContext?
    @State private var showsDeleteConfirmation = false
    @State private var errorMessage: String?

    private var store: GroupBoardStore { GroupBoardStore.shared }
    private var post: GroupPost? { store.post(postID) ?? fallback }

    var body: some View {
        NavigationStack {
            Group {
                if let post {
                    content(post)
                } else {
                    ContentUnavailableView("Объявления больше нет", systemImage: "megaphone",
                                           description: Text("Его удалили."))
                }
            }
            .navigationTitle(post?.isHomework == true ? "Задание группы" : "Объявление")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.close, besidePrimaryAction: true) { dismiss() }
                if let post {
                    ToolbarItem(placement: .primaryAction) {
                        actionsMenu(post)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editedPost) { post in
            NavigationStack {
                GroupPostComposerView(mode: .edit(post))
            }
        }
        .sheet(item: $reportContext) { context in
            ReportSheet(context: context)
        }
        .confirmationDialog("Удалить у всей группы?", isPresented: $showsDeleteConfirmation, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { delete() }
        } message: {
            Text("Публикация исчезнет у всех, в том числе из задач.")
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
            if let post, post.isAnnouncement, !post.isRead { store.markRead([post.id]) }
        }
    }

    private func content(_ post: GroupPost) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                GroupCard {
                    VStack(alignment: .leading, spacing: 14) {
                        GroupPostAuthorHeader(
                            name: post.headerName,
                            caption: "\(GroupRole.title(post.author?.role)) · \(post.createdAt.formatted(.relative(presentation: .named)))"
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            if post.isImportant {
                                GroupImportantBadge()
                            }
                            Text(post.title)
                                .font(.title2.bold())
                                .textSelection(.enabled)
                            if let body = post.body, !body.isEmpty {
                                Text(body)
                                    .font(.body)
                                    .textSelection(.enabled)
                            }
                        }
                        if let subgroup = post.subgroup {
                            Label("Подгруппа \(subgroup)", systemImage: "person.2")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if !post.attachments.isEmpty {
                    GroupCard(title: "Вложения", symbol: "paperclip") {
                        GroupAttachmentsView(attachments: post.attachments)
                    }
                }

                if let lesson = post.lesson {
                    GroupCard(title: "Пара", symbol: "calendar", tint: .red) {
                        lessonRow(lesson)
                    }
                }

                if let read = post.readCount, let audience = post.audienceCount {
                    GroupCard {
                        GroupReadProgress(read: read, audience: audience)
                    }
                }
            }
            .padding(16)
        }
        .winterBackground()
    }

    @ViewBuilder
    private func lessonRow(_ lesson: TaskLessonLink) -> some View {
        if let onOpenDay {
            Button {
                dismiss()
                onOpenDay(lesson.day)
            } label: {
                HStack {
                    TaskLessonRow(lesson: lesson, showsDay: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Открыть этот день в расписании")
        } else {
            TaskLessonRow(lesson: lesson, showsDay: true)
        }
    }

    private func actionsMenu(_ post: GroupPost) -> some View {
        Menu {
            if post.canEdit, post.isPublished {
                Button {
                    editedPost = post
                } label: {
                    Label("Изменить", systemImage: "pencil")
                }
            }
            if !post.canEdit {
                Button {
                    reportContext = Self.report(post)
                } label: {
                    Label("Пожаловаться", systemImage: "exclamationmark.bubble")
                }
            }
            if post.canDelete {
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

    static func report(_ post: GroupPost) -> ReportContext {
        ReportContext(
            subject: post.isAnnouncement ? "Жалоба на объявление группы" : "Жалоба на задание группы",
            locationType: "group_post",
            locationId: String(post.id),
            metadata: [
                "post_id": .number(Double(post.id)),
                "group_id": .number(Double(post.groupID)),
                "post_author": .string(post.author?.userId ?? ""),
                "post_title": .string(String(post.title.prefix(500))),
                "post_text_preview": .string(String((post.body ?? "").prefix(500))),
            ]
        )
    }

    private func delete() {
        Task {
            do {
                try await store.delete(postID: postID)
                HapticManager.shared.notification(.success)
                dismiss()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? "Попробуйте ещё раз."
            }
        }
    }
}

extension GroupPost {
    var headerName: String {
        if isMine { return "Вы" }
        return author?.name ?? GroupRole.title(author?.role)
    }
}
