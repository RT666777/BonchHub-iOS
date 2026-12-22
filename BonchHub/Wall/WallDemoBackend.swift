import UIKit

@MainActor
final class WallDemoBackend: WallBackend {
    static let shared = WallDemoBackend()

    private var posts: [Int: WallPost] = [:]
    private var comments: [Int: [ThreadComment]] = [:]
    private var pinnedByOwner: [String: Int] = [:]
    private var seededOwners: Set<String> = []
    private var unattachedPostPhotos: [Int: PostPhoto] = [:]
    private var unattachedCommentPhotos: [Int: CommentUploadedPhoto] = [:]
    private var settingsValue = WallSettings.defaults
    private var nextID = 1000

    private init() {}

    var isLive: Bool { false }

    private var viewerID: String {
        APIClient.shared.authenticatedUserId ?? DemoModeStore.reviewUserId
    }

    private var viewerName: String {
        DemoModeStore.profile()
            .map { [$0.firstName, $0.lastName].compactMap { $0 }.joined(separator: " ") }
            .flatMap { $0.isEmpty ? nil : $0 } ?? "Саша Невский"
    }

    func page(ownerUserID: String, beforeID: Int?, limit: Int) async throws -> WallPage {
        seedIfNeeded(ownerUserID: ownerUserID)
        let pinnedID = pinnedByOwner[ownerUserID]
        let all = posts.values
            .filter { $0.ownerUserID == ownerUserID && $0.id != pinnedID }
            .sorted { $0.id > $1.id }
        let older = beforeID.map { cursor in all.filter { $0.id < cursor } } ?? all
        let page = Array(older.prefix(limit))
        let hasMore = older.count > limit
        let isOwner = ownerUserID == viewerID
        return WallPage(
            ownerUserID: ownerUserID,
            capabilities: capabilities(isOwner: isOwner),
            settings: isOwner ? settingsValue : nil,
            pinned: beforeID == nil ? pinnedID.flatMap { posts[$0] } : nil,
            posts: page,
            postsCount: beforeID == nil ? posts.values.filter { $0.ownerUserID == ownerUserID }.count : nil,
            nextBeforeID: hasMore ? page.last?.id : nil,
            hasMore: hasMore
        )
    }

    func post(id: Int) async throws -> (post: WallPost, capabilities: WallCapabilities) {
        guard let post = posts[id] else { throw WallError.notFound }
        return (post, capabilities(isOwner: post.ownerUserID == viewerID))
    }

    func create(ownerUserID: String, body: String, photoIDs: [Int], clientPostID: String) async throws -> WallPost {
        let photos = try attach(photoIDs)
        let now = Date()
        let post = WallPost(
            id: makeID(),
            ownerUserID: ownerUserID,
            author: WallAuthor(userID: viewerID, name: viewerName, avatarURL: nil, username: "sasha_nevsky"),
            body: body.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: now,
            editedAt: nil,
            editableUntil: now.addingTimeInterval(24 * 60 * 60),
            clientPostID: clientPostID,
            photos: photos,
            reactions: .none,
            commentsCount: 0,
            isPinned: false
        )
        posts[post.id] = post
        return post
    }

    func update(postID: Int, body: String, photoIDs: [Int]) async throws -> WallPost {
        guard var post = posts[postID] else { throw WallError.notFound }
        guard post.isEditable(by: viewerID) else {
            throw WallError.refused(code: "edit_window_closed", message: "Запись можно изменить только в первые сутки после публикации.")
        }
        let kept = Dictionary(uniqueKeysWithValues: post.photos.map { ($0.id, $0) })
        post.photos = try photoIDs.map { id in
            if let photo = kept[id] { return photo }
            return try attach([id])[0]
        }
        post.body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        post.editedAt = Date()
        posts[postID] = post
        return post
    }

    func delete(postID: Int) async throws -> Int {
        guard let post = posts.removeValue(forKey: postID) else { throw WallError.notFound }
        if pinnedByOwner[post.ownerUserID] == postID { pinnedByOwner[post.ownerUserID] = nil }
        return posts.values.filter { $0.ownerUserID == post.ownerUserID }.count
    }

    func setPinned(postID: Int, isPinned: Bool) async throws -> Int? {
        guard let post = posts[postID] else { throw WallError.notFound }
        if isPinned {
            if let previous = pinnedByOwner[post.ownerUserID] { posts[previous]?.isPinned = false }
            pinnedByOwner[post.ownerUserID] = postID
            posts[postID]?.isPinned = true
        } else if pinnedByOwner[post.ownerUserID] == postID {
            pinnedByOwner[post.ownerUserID] = nil
            posts[postID]?.isPinned = false
        }
        return pinnedByOwner[post.ownerUserID]
    }

    func setReaction(postID: Int, emoji: String?) async throws -> ReactionSummary {
        guard var post = posts[postID] else { throw WallError.notFound }
        post.reactions = post.reactions.settingMine(emoji.map(ChatReactionCatalog.canonical))
        posts[postID] = post
        return post.reactions
    }

    func comments(postID: Int, beforeID: Int?, limit: Int) async throws -> (page: CommentThreadPage, capabilities: WallCapabilities) {
        guard let post = posts[postID] else { throw WallError.notFound }
        let all = comments[postID, default: []]
        let older = beforeID.map { cursor in all.filter { ($0.serverID ?? 0) < cursor } } ?? all
        let page = Array(older.suffix(limit))
        let hasMore = older.count > limit
        return (
            CommentThreadPage(comments: page, nextBeforeID: hasMore ? page.first?.serverID : nil, hasMore: hasMore),
            capabilities(isOwner: post.ownerUserID == viewerID)
        )
    }

    func createComment(postID: Int, body: String, photoID: Int?, clientCommentID: String) async throws -> ThreadComment {
        guard posts[postID] != nil else { throw WallError.notFound }
        var photo: CommentPhoto?
        if let photoID {
            guard let uploaded = unattachedCommentPhotos.removeValue(forKey: photoID) else { throw WallError.photoUnavailable }
            photo = uploaded.photo
        }
        let comment = ThreadComment(
            serverID: makeID(),
            threadID: postID,
            clientCommentID: clientCommentID,
            authorUserID: viewerID,
            authorName: viewerName,
            body: body,
            createdAt: Date(),
            isAnonymous: false,
            isDeleted: false,
            isMine: true,
            isPending: false,
            photo: photo
        )
        comments[postID, default: []].append(comment)
        posts[postID]?.commentsCount += 1
        return comment
    }

    func deleteComment(commentID: Int) async throws -> CommentDeletion {
        for (postID, thread) in comments {
            guard let index = thread.firstIndex(where: { $0.serverID == commentID }) else { continue }
            let comment = thread[index]
            if !comment.isDeleted {
                comments[postID]?[index] = ThreadComment(
                    serverID: comment.serverID,
                    threadID: postID,
                    clientCommentID: comment.clientCommentID,
                    authorUserID: comment.authorUserID,
                    authorName: comment.authorName,
                    body: "",
                    createdAt: comment.createdAt,
                    isAnonymous: false,
                    isDeleted: true,
                    isMine: comment.isMine,
                    isPending: false
                )
                posts[postID]?.commentsCount -= 1
            }
            return CommentDeletion(threadID: postID, commentID: commentID, commentsCount: posts[postID]?.commentsCount ?? 0)
        }
        throw WallError.refused(code: "comment_not_found", message: "Комментарий уже удалён.")
    }

    func setCommentReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate {
        for (postID, thread) in comments {
            guard let index = thread.firstIndex(where: { $0.serverID == commentID }) else { continue }
            var comment = thread[index]
            comment.reactions = comment.reactions.settingMine(emoji.map(ChatReactionCatalog.canonical))
            comments[postID]?[index] = comment
            return CommentReactionUpdate(threadID: postID, commentID: commentID, reactions: comment.reactions)
        }
        throw WallError.refused(code: "comment_not_found", message: "Комментарий уже удалён.")
    }

    func uploadPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> PostPhoto {
        let (url, size) = try Self.store(jpegData)
        progress(1)
        let photo = PostPhoto(
            id: makeID(),
            fullURL: url,
            previewURL: url,
            pixelWidth: Int(size.width),
            pixelHeight: Int(size.height),
            placeholder: nil
        )
        unattachedPostPhotos[photo.id] = photo
        return photo
    }

    func uploadCommentPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> CommentUploadedPhoto {
        let (url, size) = try Self.store(jpegData)
        progress(1)
        let id = makeID()
        let uploaded = CommentUploadedPhoto(
            photoID: id,
            photo: CommentPhoto(
                source: .remote(id: id, fullURL: url, previewURL: url, placeholder: nil),
                pixelWidth: Int(size.width),
                pixelHeight: Int(size.height)
            )
        )
        unattachedCommentPhotos[id] = uploaded
        return uploaded
    }

    func settings() async throws -> WallSettings { settingsValue }

    func updateSettings(_ settings: WallSettings) async throws -> WallSettings {
        settingsValue = settings
        return settings
    }

    func feedPage(beforeID: Int?, limit: Int, excluding mutedAuthorIDs: Set<String>) -> FeedWallPage {
        let owners = DemoDataFactory.publicUsers
            .filter { $0.userId != viewerID && $0.userId != DemoModeStore.reviewUserId }
            .prefix(Self.feedOwnersCount)
        owners.forEach { seedIfNeeded(ownerUserID: $0.userId) }
        let ownerAuthors = Dictionary(uniqueKeysWithValues: owners.map {
            ($0.userId, WallAuthor(userID: $0.userId, name: $0.displayName, avatarURL: $0.avatar_url, username: $0.username))
        })
        let all = posts.values
            .filter { ownerAuthors[$0.ownerUserID] != nil && !mutedAuthorIDs.contains($0.author.userID) }
            .sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        let older = beforeID.flatMap { cursor in
            all.firstIndex { $0.id == cursor }.map { Array(all[($0 + 1)...]) }
        } ?? all
        let page = Array(older.prefix(limit))
        let hasMore = older.count > limit
        return FeedWallPage(
            items: page.compactMap { post in
                ownerAuthors[post.ownerUserID].map { owner in
                    FeedWallItem(post: post, owner: owner, capabilities: capabilities(isOwner: false))
                }
            },
            nextBeforeID: hasMore ? page.last?.id : nil,
            hasMore: hasMore
        )
    }

    private static let feedOwnersCount = 3

    private func capabilities(isOwner: Bool) -> WallCapabilities {
        let postDenial: WallDenial? = !isOwner && settingsValue.whoCanPost != .everyone
            ? WallDenial(code: "owner_only", message: "Владелец закрыл стену для записей.")
            : nil
        return WallCapabilities(
            isOwner: isOwner,
            isModerator: false,
            canPost: postDenial == nil,
            postDenial: postDenial,
            canComment: true,
            commentDenial: nil,
            canReact: true
        )
    }

    private func attach(_ ids: [Int]) throws -> [PostPhoto] {
        try ids.map { id in
            guard let photo = unattachedPostPhotos.removeValue(forKey: id) else { throw WallError.photoUnavailable }
            return photo
        }
    }

    private func makeID() -> Int {
        nextID += 1
        return nextID
    }

    private static func store(_ jpegData: Data) throws -> (URL, CGSize) {
        guard let stored = DemoPostPhotos.write(jpegData) else { throw WallError.photoUnavailable }
        return stored
    }

    private func seedIfNeeded(ownerUserID: String) {
        guard seededOwners.insert(ownerUserID).inserted else { return }
        let authors = DemoDataFactory.publicUsers
            .filter { $0.userId != ownerUserID && $0.userId != viewerID && $0.userId != DemoModeStore.reviewUserId }
            .map { WallAuthor(userID: $0.userId, name: $0.displayName, avatarURL: $0.avatar_url, username: $0.username) }
        guard authors.count >= 2 else { return }
        let now = Date()
        let hour: TimeInterval = 60 * 60

        let pool: [(author: WallAuthor, body: String, age: TimeInterval, photos: [(String, UIColor)], reactions: [(String, Int)], comments: [String])] = [
            (
                authors[0],
                "Спасибо за конспекты по матанализу! Без них к коллоквиуму было бы совсем грустно 🙏",
                3 * hour,
                [],
                [("❤", 6), ("🙏", 2)],
                ["Да не за что, обращайся 🙂", "Скинь мне тоже, пожалуйста"]
            ),
            (
                authors[1],
                "Фотки с субботника у общаги — вышло очень атмосферно.",
                26 * hour,
                [("leaf.fill", .systemGreen), ("sun.max.fill", .systemOrange), ("camera.fill", .systemTeal)],
                [("🔥", 9), ("💩", 3), ("👍", 1)],
                ["Класс!", "Когда следующий?"]
            ),
            (
                authors[0],
                "С днём рождения! Пусть сессия закроется автоматами, а стипендия будет повышенной 🎉",
                5 * 24 * hour,
                [("gift.fill", .systemPink)],
                [("🎓", 4)],
                []
            ),
            (
                authors[1],
                "Забыл у тебя зарядку после пары по сетям — занесу пирожок в обмен 😅",
                7 * hour,
                [],
                [("😂", 5)],
                ["Пирожок с вишней, пожалуйста"]
            ),
            (
                authors[0],
                "Наш проект по базам данных взяли на конференцию! Спасибо за ночные созвоны 💪",
                2 * 24 * hour,
                [("trophy.fill", .systemYellow), ("person.3.fill", .systemIndigo)],
                [("🔥", 12), ("❤", 4)],
                ["Поздравляю!", "Заслуженно", "Скинь потом слайды"]
            ),
            (
                authors[1],
                "Если что, в четверг собираемся в 512 разбирать билеты к экзамену — приходи.",
                3 * 24 * hour,
                [],
                [("👍", 7)],
                ["Буду", "А во сколько?"]
            ),
            (
                authors[0],
                "Спасибо, что выручил на лабе по физике — без тебя бы не сдали 🙌",
                9 * hour,
                [],
                [("🙏", 3), ("❤", 2)],
                []
            ),
            (
                authors[1],
                "Вид с крыши корпуса на Большевиков — лучшее, что было за неделю.",
                30 * hour,
                [("building.2.fill", .systemPurple)],
                [("🔥", 6)],
                ["Как вы туда попали?!"]
            ),
            (
                authors[0],
                "Удачи на защите курсовой завтра! Всё получится 🍀",
                4 * 24 * hour,
                [],
                [("❤", 5), ("👍", 2)],
                ["Спасибо!"]
            )
        ]
        let shift = DemoDataFactory.publicUsers.firstIndex { $0.userId == ownerUserID } ?? 0
        let seeds = (0..<3).map { offset in
            var seed = pool[(shift * 3 + offset) % pool.count]
            seed.age += TimeInterval(shift) * 40 * 60
            return seed
        }

        for seed in seeds.reversed() {
            let id = makeID()
            let createdAt = now.addingTimeInterval(-seed.age)
            let photos = seed.photos.enumerated().compactMap { index, spec in
                DemoPostPhotos.rendered(id: id * 10 + index, symbol: spec.0, tint: spec.1, portrait: seed.photos.count == 1)
            }
            posts[id] = WallPost(
                id: id,
                ownerUserID: ownerUserID,
                author: seed.author,
                body: seed.body,
                createdAt: createdAt,
                editedAt: nil,
                editableUntil: createdAt.addingTimeInterval(24 * hour),
                clientPostID: nil,
                photos: photos,
                reactions: ReactionSummary(
                    counts: seed.reactions.map { ReactionCount(emoji: $0.0, count: $0.1) },
                    mine: nil,
                    version: 1,
                    isMineKnown: true
                ),
                commentsCount: seed.comments.count,
                isPinned: false
            )
            comments[id] = seed.comments.enumerated().map { offset, text in
                let author = authors[(offset + 1) % authors.count]
                return ThreadComment(
                    serverID: makeID(),
                    threadID: id,
                    clientCommentID: nil,
                    authorUserID: author.userID,
                    authorName: author.name,
                    body: text,
                    createdAt: createdAt.addingTimeInterval(TimeInterval(offset + 1) * 20 * 60),
                    isAnonymous: false,
                    isDeleted: false,
                    isMine: false,
                    isPending: false
                )
            }
        }
    }
}
