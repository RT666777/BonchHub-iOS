import SwiftUI

struct WallSections: View {
    @ObservedObject var model: WallScreenModel
    let showsHeader: Bool
    var focus: FocusState<WallField?>.Binding

    @ObservedObject private var store = WallPostStore.shared
    @EnvironmentObject private var messaging: UserMessagingStore
    @Environment(\.openUserProfile) private var openUserProfile

    static func bottomRowID(of field: WallField) -> String {
        switch field {
        case .composer: "wall-composer"
        case let .editor(postID): "wall-editor-\(postID)"
        }
    }

    private static let postSpacing: CGFloat = 10

    private var feed: WallFeed { model.feed }
    private var capabilities: WallCapabilities { feed.capabilities }
    private var viewerID: String? { feed.viewerID }

    private var visiblePostIDs: [Int] {
        feed.visiblePostIDs(hiding: messaging.blockedUserIds)
            .filter { store.post(id: $0) != nil }
    }

    var body: some View {
        topSection

        switch feed.state {
        case .loading:
            Section {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .accessibilityLabel("Загрузка стены")
            }
        case let .failed(message):
            Section {
                VStack(spacing: 10) {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Повторить") { feed.reload() }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
        case .loaded:
            posts
        }
    }

    @ViewBuilder
    private var topSection: some View {
        let isKnown = feed.state == .loaded
        if isKnown, capabilities.canPost {
            Section {
                WallComposerRows(
                    composer: model.composer,
                    placeholder: capabilities.isOwner ? "Что у вас нового?" : "Написать на стене",
                    focus: focus,
                    field: .composer,
                    onSubmit: { [composer = model.composer, feed] in
                        Task { await composer.submit(to: feed) }
                    }
                )
            } header: {
                header
            } footer: {
                if visiblePostIDs.isEmpty {
                    Text(capabilities.isOwner
                         ? "Здесь пока пусто. Записи на стене видят все, кому виден ваш профиль."
                         : "Записей пока нет — напишите первым.")
                }
            }
            .listSectionSpacing(.custom(Self.postSpacing))
        } else if showsHeader || isKnown {
            Section {
                EmptyView()
            } header: {
                header
            } footer: {
                if isKnown {
                    VStack(alignment: .leading, spacing: 6) {
                        if let denial = capabilities.postDenial {
                            Label(denial.message, systemImage: "lock")
                        }
                        if visiblePostIDs.isEmpty {
                            Text("Записей пока нет.")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if showsHeader {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Стена")
                if let count = feed.postsCount, count > 0 {
                    Text("\(count)")
                        .foregroundStyle(.secondary)
                }
            }
            .headerProminence(.increased)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private var posts: some View {
        let ids = visiblePostIDs
        ForEach(Self.groups(of: ids, editing: model.editor?.editingPostID), id: \.key) { group in
            Section {
                ForEach(group.ids, id: \.self) { id in
                    if let post = store.post(id: id) {
                        row(for: post)
                            .onAppear {
                                guard id == ids.last else { return }
                                Task { await feed.loadMore() }
                            }
                    }
                }
            }
            .listSectionSpacing(.custom(Self.postSpacing))
        }

        if feed.isLoadingMore {
            Section {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func row(for post: WallPost) -> some View {
        if let editor = model.editor, editor.editingPostID == post.id {
            WallComposerRows(
                composer: editor,
                placeholder: "Текст записи",
                focus: focus,
                field: .editor(postID: post.id),
                onSubmit: { model.saveEditing() },
                onCancelEditing: { model.cancelEditing() }
            )
        } else {
            WallPostCard(
                post: post,
                canReact: capabilities.canReact,
                canComment: capabilities.canComment,
                actions: actions(for: post)
            )
        }
    }

    static func groups(of ids: [Int], editing editingID: Int?) -> [(key: String, ids: [Int])] {
        guard let editingID, let index = ids.firstIndex(of: editingID) else {
            return ids.isEmpty ? [] : [("posts", ids)]
        }
        return [
            ("posts", Array(ids[..<index])),
            ("editor", [editingID]),
            ("after-editor", Array(ids[(index + 1)...]))
        ]
        .filter { !$0.ids.isEmpty }
    }

    private func actions(for post: WallPost) -> WallPostCardActions {
        let isOwn = post.isAuthored(by: viewerID)
        return WallPostCardActions(
            onOpenAuthor: post.author.userID == feed.ownerUserID ? nil : { [openUserProfile] in
                let authorID = post.author.userID
                if let openUserProfile {
                    openUserProfile(userID: authorID)
                } else {
                    UserProfilePresenter.shared.open(userID: authorID)
                }
            },
            onOpenComments: {
                model.openComments(for: post, blockedUserIDs: messaging.blockedUserIds)
            },
            onEdit: post.isEditable(by: viewerID) ? {
                withAnimation(.wallLayout) {
                    model.beginEditing(post)
                }
            } : nil,
            onTogglePin: capabilities.isOwner ? { model.togglePin(post) } : nil,
            onDelete: capabilities.canDelete(post, viewerID: viewerID) ? { model.pendingDeletion = post } : nil,
            onReport: !isOwn && viewerID != nil ? { model.report = WallReport.postContext(post) } : nil
        )
    }
}

