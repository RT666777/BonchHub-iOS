import SwiftUI
import UIKit

struct WallPostCardActions {
    var onOpenAuthor: (() -> Void)?
    var onOpenComments: () -> Void
    var onEdit: (() -> Void)?
    var onTogglePin: (() -> Void)?
    var onDelete: (() -> Void)?
    var onReport: (() -> Void)?
    var onMuteAuthor: (() -> Void)?
    var onOpenWallOwner: (() -> Void)?
}

struct WallPostCard: View {
    let post: WallPost
    let canReact: Bool
    let canComment: Bool
    let actions: WallPostCardActions
    var wallOwner: WallAuthor?
    var menuBackground: UIColor = .systemGroupedBackground
    var namesOpenProfile = true

    @ObservedObject private var store = WallPostStore.shared
    @StateObject private var photoGallery = PhotoGalleryPresentation()
    @State private var reactionsBar = ReactionsBarHandle()
    @State private var menu = FeedCardMenuTrigger()

    var body: some View {
        HStack(alignment: .top, spacing: FeedMetrics.columnSpacing) {
            avatarColumn
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    PostAuthorLine(
                        name: post.author.name,
                        date: post.createdAt,
                        isPinned: post.isPinned,
                        isEdited: post.editedAt != nil,
                        onOpenName: namesOpenProfile ? actions.onOpenAuthor : nil
                    )
                    .padding(.bottom, -4)

                    if let wallOwner {
                        wallOwnerLine(wallOwner)
                            .padding(.top, -2)
                    }

                    if !post.body.isEmpty {
                        WallPostText(text: post.body)
                    }

                    if !post.photos.isEmpty {
                        PostPhotoMosaic(photos: post.photos, gallery: photoGallery)
                            .padding(.top, 2)
                    }
                }
                .opensComments(showsComments ? actions.onOpenComments : nil)

                if showsActionsRow {
                    actionsRow
                        .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .reactionDoubleTap(
            isEnabled: canReact,
            mine: { [store, postID = post.id] in store.mine(for: postID) },
            toggle: { [store, postID = post.id] in store.toggleReaction($0, postID: postID) }
        )
        .feedCardMenu(trigger: menu, background: menuBackground, liftMargin: FeedMetrics.rowInset) { menuContent }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
        .photoGallery(
            photoGallery,
            photos: post.photos.map(\.galleryPhoto),
            header: PhotoViewerHeader(title: post.author.name, subtitle: WallDateLabel.text(for: post.createdAt))
        )
    }

    @ViewBuilder
    private var avatarColumn: some View {
        let size = FeedMetrics.avatarSize
        if let wallOwner {
            ZStack(alignment: .bottomTrailing) {
                authorButton {
                    AvatarView(url: post.author.avatarURL, name: post.author.name, size: size)
                        .mask {
                            Rectangle()
                                .overlay(alignment: .bottomTrailing) {
                                    Circle()
                                        .frame(width: WallOwnerBadge.cutout, height: WallOwnerBadge.cutout)
                                        .offset(x: WallOwnerBadge.overhang + WallOwnerBadge.ring, y: WallOwnerBadge.overhang + WallOwnerBadge.ring)
                                        .blendMode(.destinationOut)
                                }
                                .compositingGroup()
                        }
                }
                wallOwnerButton {
                    AvatarView(url: wallOwner.avatarURL, name: wallOwner.name, size: WallOwnerBadge.size)
                }
                .offset(x: WallOwnerBadge.overhang, y: WallOwnerBadge.overhang)
            }
            .frame(width: size, height: size)
        } else {
            authorButton {
                AvatarView(url: post.author.avatarURL, name: post.author.name, size: size)
            }
        }
    }

    @ViewBuilder
    private func wallOwnerLine(_ owner: WallAuthor) -> some View {
        let label = (Text("на стене ").foregroundStyle(.secondary)
            + Text(owner.name).fontWeight(.semibold).foregroundStyle(.primary))
            .font(.footnote)
            .lineLimit(1)
            .contentShape(Rectangle())
        if namesOpenProfile {
            wallOwnerButton { label }
                .accessibilityLabel("На стене: \(owner.name)")
                .accessibilityHint("Открыть профиль")
        } else {
            label
                .accessibilityLabel("На стене: \(owner.name)")
        }
    }

    @ViewBuilder
    private func wallOwnerButton<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        if let onOpenWallOwner = actions.onOpenWallOwner {
            Button(action: onOpenWallOwner, label: label)
                .buttonStyle(.feedPress)
        } else {
            label()
        }
    }

    @ViewBuilder
    private func authorButton<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        if let onOpenAuthor = actions.onOpenAuthor {
            Button(action: onOpenAuthor, label: label)
                .buttonStyle(.feedPress)
        } else {
            label()
        }
    }

    private var showsAddReactionButton: Bool {
        canReact && post.reactions.isEmpty
    }

    private var showsReactions: Bool {
        !post.reactions.isEmpty || showsAddReactionButton
    }

    private var showsComments: Bool {
        canComment || post.commentsCount > 0
    }

    private var showsShare: Bool {
        !post.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showsActionsRow: Bool {
        showsReactions || showsComments || showsShare
    }

    private var actionsRow: some View {
        HStack(alignment: .top, spacing: ChatReactionLayout.itemSpacing) {
            ReactionsBar(
                reactions: post.reactions,
                isInteractive: canReact,
                showsAddButton: showsAddReactionButton,
                handle: reactionsBar,
                onToggle: { key in
                    store.toggleReaction(key, postID: post.id)
                },
                onAddReaction: { menu() }
            )
            .frame(maxWidth: .infinity, alignment: .leading)

            if showsComments {
                Button(action: actions.onOpenComments) {
                    HStack(spacing: 5) {
                        Image(systemName: "bubble.right")
                        if post.commentsCount > 0 {
                            Text(FeedFormat.count(post.commentsCount))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(post.commentsCount)))
                        }
                    }
                }
                .accessibilityLabel(post.commentsCount > 0 ? Self.comments(post.commentsCount) : "Комментировать")
                .animation(.snappy, value: post.commentsCount)
            }

            if showsShare {
                ShareLink(item: post.body) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Поделиться")
            }
        }
        .buttonStyle(FeedActionPillStyle())
    }

    private static func comments(_ n: Int) -> String {
        "\(n) \(FeedFormat.plural(n, "комментарий", "комментария", "комментариев"))"
    }

    private var menuContent: FeedCardMenuContent {
        let postID = post.id
        let store = store
        return FeedCardMenuContent(
            reactions: canReact
                ? .init(
                    chosen: store.mine(for: postID),
                    toggle: { store.toggleReaction($0, postID: postID) },
                    bar: reactionsBar
                )
                : nil,
            actions: menuActions
        )
    }

    private var menuActions: [ChatContextMenuAction] {
        var items: [ChatContextMenuAction] = []
        let body = post.body
        if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = body
            })
        }
        if let onEdit = actions.onEdit {
            items.append(ChatContextMenuAction(title: "Изменить", systemImage: "pencil", handler: onEdit))
        }
        if let onTogglePin = actions.onTogglePin {
            items.append(ChatContextMenuAction(
                title: post.isPinned ? "Открепить" : "Закрепить",
                systemImage: post.isPinned ? "pin.slash" : "pin",
                handler: onTogglePin
            ))
        }
        if let onMuteAuthor = actions.onMuteAuthor {
            items.append(ChatContextMenuAction(
                title: "Скрыть \(post.author.name)",
                systemImage: "person.crop.circle.badge.minus",
                handler: onMuteAuthor
            ))
        }
        if let onDelete = actions.onDelete {
            items.append(ChatContextMenuAction(title: "Удалить", systemImage: "trash", isDestructive: true, handler: onDelete))
        }
        if let onReport = actions.onReport {
            items.append(ChatContextMenuAction(
                title: "Пожаловаться",
                systemImage: "exclamationmark.bubble",
                isDestructive: true,
                handler: onReport
            ))
        }
        return items
    }
}

private extension View {
    @ViewBuilder
    func opensComments(_ action: (() -> Void)?) -> some View {
        if let action {
            contentShape(Rectangle())
                .onTapGesture(perform: action)
        } else {
            self
        }
    }
}

private enum WallOwnerBadge {
    static let size: CGFloat = 20
    static let overhang: CGFloat = 4
    static let ring: CGFloat = 2
    static let cutout = size + ring * 2
}
