import SwiftUI
import UIKit

struct FeedPostRow: View {
    let post: FeedPost
    let store: FeedStore
    let onOpen: () -> Void
    let onReply: () -> Void
    let onShowReplies: () -> Void
    let onEdit: () -> Void
    let onReport: (ReportContext) -> Void

    @StateObject private var photoGallery = PhotoGalleryPresentation()
    @State private var reactionsBar = ReactionsBarHandle()
    @State private var menu = FeedCardMenuTrigger()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: FeedMetrics.columnSpacing) {
                VStack(spacing: 6) {
                    FeedAuthorAvatar(author: post.author, size: FeedMetrics.avatarSize)
                    if post.topReply != nil {
                        FeedThreadLine()
                    }
                }
                .frame(width: FeedMetrics.avatarSize)
                .opensPost(onOpen)

                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        FeedAuthorLine(author: post.author, date: post.createdAt, opensProfile: false)
                            .padding(.bottom, -4)
                        FeedPostBody(post: post, store: store, photoGallery: photoGallery)
                    }
                    .opensPost(onOpen)
                    FeedPostActions(
                        post: post,
                        reactionsBar: reactionsBar,
                        onToggleReaction: { store.toggleReaction($0, postID: post.id) },
                        onAddReaction: { menu() },
                        onReply: onShowReplies
                    )
                    .padding(.top, 2)
                    .padding(.bottom, post.topReply != nil ? 10 : 0)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            if let reply = post.topReply {
                topReplyRow(reply)
                    .opensPost(onOpen)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, FeedMetrics.rowInset)
        .padding(.vertical, 12)
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)
                .accessibilityHidden(true)
        }
        .accessibilityAction(named: "Открыть запись", onOpen)
        .reactionDoubleTap(
            isEnabled: post.capabilities.canReact,
            mine: { [reactions = post.reactions] in reactions.mine },
            toggle: { [store, postID = post.id] in store.toggleReaction($0, postID: postID) }
        )
        .feedCardMenu(trigger: menu) { menuContent }
        .photoGallery(
            photoGallery,
            photos: post.photos.map(\.galleryPhoto),
            header: PhotoViewerHeader(title: post.author.name, subtitle: WallDateLabel.text(for: post.createdAt))
        )
    }

    private func topReplyRow(_ reply: FeedReply) -> some View {
        HStack(alignment: .top, spacing: FeedMetrics.columnSpacing) {
            FeedAuthorAvatar(author: reply.author, size: FeedMetrics.avatarSize)
            VStack(alignment: .leading, spacing: 4) {
                if let reason = post.topReplyReason, let caption = reason.caption {
                    HStack(spacing: 4) {
                        Image(systemName: reason.systemImage)
                            .imageScale(.small)
                        Text(caption)
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, -2)
                }
                FeedAuthorLine(
                    author: reply.author,
                    date: reply.createdAt,
                    isPostAuthor: reply.author.id == post.author.id,
                    opensProfile: false
                )
                Text(WallPostText.attributed(reply.body))
                    .font(.body)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                let more = post.replyCount - 1
                if more > 0 {
                    Text("Ещё \(FeedFormat.replies(more))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }
        }
    }

    private var menuContent: FeedCardMenuContent {
        let store = store
        let postID = post.id
        var actions: [ChatContextMenuAction] = []
        if post.acceptsReplies {
            actions.append(ChatContextMenuAction(title: "Ответить", systemImage: "arrowshape.turn.up.left", handler: onReply))
        }
        let body = post.body
        if !body.isEmpty {
            actions.append(ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = body
            })
        }
        if !post.capabilities.isMine {
            let author = post.author
            actions.append(ChatContextMenuAction(title: "Не интересно", systemImage: "eye.slash") {
                store.hide(postID: postID)
            })
            actions.append(ChatContextMenuAction(title: "Скрыть \(author.name)", systemImage: "person.crop.circle.badge.minus") {
                store.mute(author)
            })
        }
        if post.isEditable() {
            actions.append(ChatContextMenuAction(title: "Изменить", systemImage: "pencil", handler: onEdit))
        }
        if post.capabilities.canDelete {
            actions.append(ChatContextMenuAction(title: "Удалить", systemImage: "trash", isDestructive: true) {
                store.delete(postID: postID)
            })
        }
        if !post.capabilities.isMine {
            let context = FeedReport.postContext(post)
            let onReport = onReport
            actions.append(ChatContextMenuAction(title: "Пожаловаться", systemImage: "exclamationmark.bubble", isDestructive: true) {
                onReport(context)
            })
        }
        return FeedCardMenuContent(
            reactions: post.capabilities.canReact
                ? .init(chosen: post.reactions.mine, toggle: { store.toggleReaction($0, postID: postID) }, bar: reactionsBar)
                : nil,
            actions: actions
        )
    }
}

private extension View {
    func opensPost(_ onOpen: @escaping () -> Void) -> some View {
        contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
    }
}

struct FeedPostBody: View {
    let post: FeedPost
    let store: FeedStore
    @ObservedObject var photoGallery: PhotoGalleryPresentation
    var isDetail = false

    var body: some View {
        if !post.body.isEmpty {
            if isDetail {
                Text(WallPostText.attributed(post.body))
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            } else {
                WallPostText(text: post.body)
            }
        }
        if !post.photos.isEmpty {
            PostPhotoMosaic(photos: post.photos, gallery: photoGallery)
                .padding(.top, 2)
        }
        if let poll = post.poll {
            FeedPollView(
                poll: poll,
                onVote: { store.vote(postID: post.id, optionID: $0) },
                onRetract: { store.retractVote(postID: post.id) }
            )
            .padding(.top, 2)
        }
        if let lesson = post.lesson {
            FeedLessonCard(lesson: lesson)
        }
    }
}

enum FeedReport {
    static func postContext(_ post: FeedPost) -> ReportContext {
        ReportContext(
            subject: "Жалоба на запись в ленте",
            locationType: "feed_post",
            locationId: String(post.id),
            metadata: [
                "post_id": .number(Double(post.id)),
                "post_author": .string(post.author.id),
                "post_text_preview": .string(String(post.body.prefix(500))),
                "post_photo_urls": .string(post.photos.map(\.fullURL.absoluteString).joined(separator: " ")),
                "screen": .string("feed")
            ],
            descriptionPlaceholder: "Опишите, что не так с этой записью...",
            footerText: "Жалоба отправит запись на проверку модерацией.",
            successMessage: "Спасибо, запись будет проверена модерацией."
        )
    }

    static func replyContext(_ reply: FeedReply, postID: Int) -> ReportContext {
        ReportContext(
            subject: "Жалоба на ответ в ленте",
            locationType: "feed_reply",
            locationId: String(reply.id),
            metadata: [
                "post_id": .number(Double(postID)),
                "reply_id": .number(Double(reply.id)),
                "reply_author": .string(reply.author.id),
                "reply_text_preview": .string(String(reply.body.prefix(500))),
                "screen": .string("feed_post")
            ],
            descriptionPlaceholder: "Опишите, что не так с этим ответом...",
            footerText: "Жалоба отправит ответ на проверку модерацией.",
            successMessage: "Спасибо, ответ будет проверен модерацией."
        )
    }
}
