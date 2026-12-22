import SwiftUI
import UIKit

struct FeedPostDetailView: View {
    let postID: Int
    var startsReplying = false

    @State private var store = FeedStore.shared
    @State private var sort: ReplySort = .top
    @State private var shownSort: ReplySort = .top
    @State private var draft = ""
    @State private var replyTarget: FeedReply?
    @State private var replyBarHeight: CGFloat = 0
    @State private var expandedReplyIDs: Set<Int> = []
    @State private var pinnedReplyIDs: Set<Int> = []
    @State private var awaitedReplyID: Int?
    @State private var replyGeometry = ReplyGeometry()
    @State private var report: ReportContext?
    @State private var editing: FeedPost?
    @State private var live = FeedPostLiveSubscription()
    @State private var didStartReplying = false
    @State private var highlightedReplyID: Int?
    @State private var highlightTask: Task<Void, Never>?
    @State private var didLoadReplies = false
    @State private var loadFailed = false
    @State private var isSending = false
    @State private var sendError: String?
    @FocusState private var isFieldFocused: Bool
    @State private var focusRequestedAt = Date.distantPast
    @State private var keyboardFollower = KeyboardLayoutFollower.Handle()
    @State private var listKeyboard = ReplyListKeyboard()
    @Environment(\.displayScale) private var displayScale

    typealias ReplySort = FeedReplySort

    private final class ReplyGeometry {
        var viewport: CGRect = .zero
        var awaitedFrame: CGRect?
        var headerFrame: CGRect?

        var isHeaderReachable: Bool {
            guard let headerFrame, !viewport.isEmpty else { return false }
            return headerFrame.maxY >= viewport.minY
        }
    }

    private static let collapsedChildCount = 2
    private static let headerRowID = "replies-header"
    private static let keyboardHideDuration: Duration = .milliseconds(450)

    var body: some View {
        Group {
            if loadFailed || store.isGone(postID) {
                ContentUnavailableView("Запись удалена", systemImage: "text.bubble")
            } else if let post = store.post(postID) {
                content(post)
            } else {
                ProgressView()
            }
        }
        .task(id: postID) { await load() }
        .onAppear {
            live.start(postID: postID, store: store, reload: { await reloadAfterGap() })
            if draft.isEmpty {
                draft = TextDrafts.text(for: replyDraftKey)
            }
        }
        .onChange(of: draft) { _, newValue in
            TextDrafts.save(newValue, for: replyDraftKey)
        }
        .onDisappear { live.stop() }
        .alert("Ответ не отправлен", isPresented: Binding(get: { sendError != nil }, set: { if !$0 { sendError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sendError ?? "")
        }
    }

    private func load() async {
        store.impressions.opened(postID: postID)
        do {
            try await store.loadPost(postID)
            try await store.loadReplies(postID: postID, sort: sort)
            didLoadReplies = true
        } catch is CancellationError {
        } catch FeedError.notFound {
            loadFailed = true
        } catch {
            didLoadReplies = true
            if store.post(postID) == nil { loadFailed = true }
        }
    }

    private func reloadAfterGap() async {
        try? await store.loadPost(postID)
        try? await store.loadReplies(postID: postID, sort: sort)
    }

    private func content(_ post: FeedPost) -> some View {
        ScrollViewReader { proxy in
            List {
                FeedPostHero(
                    post: post,
                    store: store,
                    onReply: { startReply(to: nil) },
                    onEdit: { editing = post },
                    onReport: { report = $0 }
                )
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(Color(UIColor.separator))
                            .frame(height: 1 / displayScale)
                            .accessibilityHidden(true)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .background(EnclosingScrollViewFinder { [listKeyboard] in listKeyboard.attach(to: $0) })

                repliesHeader(post)
                    .id(Self.headerRowID)
                    .listRowSeparator(.hidden)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { [replyGeometry] frame in
                        replyGeometry.headerFrame = frame
                    }

                if post.replies.isEmpty && !didLoadReplies {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowSeparator(.hidden)
                } else if post.replies.isEmpty {
                    Text(post.acceptsReplies ? "Ответов пока нет — напишите первым." : post.capabilities.replyDenial ?? "Автор закрыл ответы.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowSeparator(.hidden)
                } else if !post.acceptsReplies {
                    Label(post.capabilities.replyDenial ?? "Автор закрыл ответы", systemImage: "lock")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }

                let threads = ordered(post.replies)
                ForEach(threads) { reply in
                    replyThread(reply, post: post, proxy: proxy)
                        .onAppear {
                            guard reply.id == threads.last?.id else { return }
                            Task { await store.loadMoreReplies(postID: postID) }
                        }
                }
                if store.replyState(postID)?.isLoadingMore == true {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .scrollDismissesKeyboard(.never)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { dismissKeyboard(duringScroll: true) }
            }
            .animation(.smooth, value: threadLayout(post))
            .animation(.smooth, value: expandedReplyIDs)
            .onChange(of: replyTarget?.id) { _, id in listKeyboard.targetID = id }
            .onChange(of: sort) {
                withAnimation(.smooth) { shownSort = sort }
                Task { try? await store.loadReplies(postID: postID, sort: sort) }
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                let frame = proxy.frame(in: .global)
                let insets = proxy.safeAreaInsets
                return CGRect(
                    x: frame.minX,
                    y: frame.minY + insets.top,
                    width: frame.width,
                    height: max(0, frame.height - insets.top - insets.bottom)
                )
            } action: { [replyGeometry] viewport in
                replyGeometry.viewport = viewport
            }
            .replyBar {
                if post.acceptsReplies {
                    replyBar(post, proxy: proxy)
                        .keepsKeyboardOnTap()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [listKeyboard] height in
                            listKeyboard.barHeight = height
                            replyBarHeight = height
                        }
                }
            }
            .overlay(alignment: .bottom) {
                if let replyTarget, post.acceptsReplies {
                    replyTargetPlate(replyTarget)
                        .padding(.horizontal, FeedMetrics.rowInset)
                        .padding(.bottom, replyBarHeight)
                        .transition(FeedReplyPlateTransition())
                }
            }
        }
        .dismissesKeyboardOnTap($isFieldFocused) { dismissKeyboard() }
        .background(KeyboardLayoutFollower(handle: keyboardFollower).accessibilityHidden(true))
        .navigationTitle("Запись")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarAlongsideTransition()
        .sheet(item: $report) { context in
            ReportSheet(context: context) { _ in }
        }
        .sheet(item: $editing) { post in
            FeedComposerView(store: store, editing: post)
        }
        .task {
            guard startsReplying, post.acceptsReplies, !didStartReplying else { return }
            didStartReplying = true
            try? await Task.sleep(for: .milliseconds(450))
            isFieldFocused = true
        }
    }

    private func repliesHeader(_ post: FeedPost) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Ответы")
                .font(.headline)
            if post.replyCount > 0 {
                Text("\(post.replyCount)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(post.replyCount)))
            }
            Spacer()
            if post.replies.count > 1 || store.replyState(postID)?.nextOffset != nil {
                Menu {
                    Picker("Порядок", selection: $sort) {
                        ForEach(ReplySort.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(sort.title)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.subheadline)
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 14, leading: FeedMetrics.rowInset, bottom: 6, trailing: FeedMetrics.rowInset))
    }

    private func sorted(_ replies: [FeedReply]) -> [FeedReply] {
        switch shownSort {
        case .top: replies.sorted { ($0.reactionsTotal, -$0.id) > ($1.reactionsTotal, -$1.id) }
        case .recent: replies.sorted { $0.id > $1.id }
        }
    }

    private func ordered(_ replies: [FeedReply]) -> [FeedReply] {
        guard let state = store.replyState(postID), state.sort == shownSort else { return sorted(replies) }
        let byID = Dictionary(replies.map { ($0.id, $0) }, uniquingKeysWith: { lhs, _ in lhs })
        let ranked = Set(state.order)
        let fresh = replies
            .filter { !ranked.contains($0.id) }
            .sorted { $0.createdAt > $1.createdAt }
        return fresh + state.order.compactMap { byID[$0] }
    }

    private func threadLayout(_ post: FeedPost) -> [[Int]] {
        post.replies.map { [$0.id] + $0.children.map(\.id) }
    }

    private func visibleChildren(of reply: FeedReply) -> [FeedReply] {
        guard !expandedReplyIDs.contains(reply.id) else { return reply.children }
        return reply.children.enumerated()
            .filter { $0.offset < Self.collapsedChildCount || pinnedReplyIDs.contains($0.element.id) }
            .map(\.element)
    }

    @ViewBuilder
    private func replyThread(_ reply: FeedReply, post: FeedPost, proxy: ScrollViewProxy) -> some View {
        let isExpanded = expandedReplyIDs.contains(reply.id)
        let visibleChildren = visibleChildren(of: reply)
        let hiddenCount = reply.children.count - visibleChildren.count
        let canCollapse = isExpanded && reply.children.count > Self.collapsedChildCount
        let hasToggle = hiddenCount > 0 || canCollapse

        replyRow(reply, post: post, isNested: false, proxy: proxy)

        ForEach(visibleChildren) { child in
            replyRow(child, post: post, isNested: true, proxy: proxy)
        }

        if hasToggle {
            Button {
                withAnimation(.smooth) {
                    if hiddenCount > 0 {
                        _ = expandedReplyIDs.insert(reply.id)
                    } else {
                        _ = expandedReplyIDs.remove(reply.id)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(Color(UIColor.separator))
                        .frame(width: FeedMetrics.replyAvatarSize, height: 1 / displayScale)
                        .accessibilityHidden(true)
                    Text(hiddenCount > 0 ? "Показать ещё \(FeedFormat.replies(hiddenCount))" : "Скрыть ответы")
                        .contentTransition(.opacity)
                }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.feedPress(scale: 0.96))
            .foregroundStyle(.secondary)
            .listRowInsets(EdgeInsets(top: 0, leading: FeedMetrics.textLeading, bottom: 0, trailing: FeedMetrics.rowInset))
            .listRowSeparator(.hidden)
        }
    }

    private func replyRow(_ reply: FeedReply, post: FeedPost, isNested: Bool, proxy: ScrollViewProxy) -> some View {
        FeedReplyRow(
            reply: reply,
            post: post,
            store: store,
            isNested: isNested,
            isHighlighted: highlightedReplyID == reply.id,
            onReply: { startReply(to: reply) },
            onShowReply: { showReply($0, in: post, proxy: proxy) },
            onReport: { report = $0 }
        )
        .id(reply.id)
        .onGeometryChange(for: CGRect?.self) { proxy in
            reply.id == replyTarget?.id ? proxy.frame(in: .global) : nil
        } action: { [listKeyboard] frame in
            guard let frame else { return }
            listKeyboard.targetFrame = (reply.id, frame)
        }
        .onGeometryChange(for: CGRect?.self) { proxy in
            reply.id == awaitedReplyID ? proxy.frame(in: .global) : nil
        } action: { [replyGeometry] frame in
            guard let frame else { return }
            replyGeometry.awaitedFrame = frame
            Task { @MainActor in revealSentReply(reply.id, proxy: proxy) }
        }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }

    private func showReply(_ replyID: Int, in post: FeedPost, proxy: ScrollViewProxy) {
        guard let thread = post.replies.first(where: { $0.id == replyID || $0.children.contains { $0.id == replyID } }) else {
            return
        }
        let isHidden = thread.id != replyID
            && !visibleChildren(of: thread).contains { $0.id == replyID }
        if isHidden {
            withAnimation(.smooth) { _ = expandedReplyIDs.insert(thread.id) }
        }
        highlightTask?.cancel()
        highlightTask = Task {
            if isHidden {
                try? await Task.sleep(for: .milliseconds(100))
            }
            withAnimation(.smooth) { proxy.scrollTo(replyID, anchor: .center) }
            withAnimation(.easeOut(duration: 0.2)) { highlightedReplyID = replyID }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.6)) { highlightedReplyID = nil }
        }
    }

    private func startReply(to reply: FeedReply?) {
        withAnimation(.snappy) { replyTarget = reply }
        listKeyboard.targetID = reply?.id
        focusRequestedAt = .now
        if isFieldFocused { listKeyboard.revealTargetAboveKeyboard() }
        isFieldFocused = true
    }

    private func dismissKeyboard(duringScroll: Bool = false) {
        DispatchQueue.main.async {
            guard Date.now.timeIntervalSince(focusRequestedAt) > 0.4, isFieldFocused else { return }
            if duringScroll { keyboardFollower.armForNextChange() }
            isFieldFocused = false
        }
    }

    private func replyBar(_ post: FeedPost, proxy: ScrollViewProxy) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ваш ответ", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($isFieldFocused)
                .submitLabel(.send)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .modifier(FeedFieldBackground())

            if !trimmedDraft.isEmpty {
                sendButton(post, proxy: proxy)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy, value: trimmedDraft.isEmpty)
        .padding(.horizontal, FeedMetrics.rowInset)
        .padding(.vertical, 8)
    }

    private func replyTargetPlate(_ replyTarget: FeedReply) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("В ответ \(Text(replyTarget.author.name).fontWeight(.semibold))")
                    .foregroundStyle(.primary)
                Text(replyTarget.body)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                withAnimation(.snappy) { self.replyTarget = nil }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.feedPress(scale: 0.85))
            .foregroundStyle(.secondary)
            .accessibilityLabel("Отменить ответ")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .modifier(FeedReplyTargetBackground())
        .keepsKeyboardOnTap()
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [listKeyboard] height in
            listKeyboard.plateHeight = height + Self.plateSpacing
        }
    }

    private static let plateSpacing: CGFloat = 8

    @ViewBuilder
    private func sendButton(_ post: FeedPost, proxy: ScrollViewProxy) -> some View {
        let label = Image(systemName: "arrow.up")
            .font(.body.weight(.semibold))
            .frame(width: 32, height: 32)
        if #available(iOS 26.0, *) {
            Button { send(post, proxy: proxy) } label: { label }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Отправить")
        } else {
            Button { send(post, proxy: proxy) } label: { label }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Отправить")
        }
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var replyDraftKey: TextDrafts.Key? { TextDrafts.key("feedReply.\(postID)") }

    private func send(_ post: FeedPost, proxy: ScrollViewProxy) {
        let text = trimmedDraft
        guard !text.isEmpty, !isSending else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        let target = replyTarget
        DispatchQueue.main.async {
            isFieldFocused = false
            DispatchQueue.main.async {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    draft = ""
                    replyTarget = nil
                }
            }
        }
        let sentAt = ContinuousClock.now
        isSending = true
        Task {
            defer { isSending = false }
            do {
                let reply = try await store.sendReply(postID: post.id, to: target?.id, text: text)
                try? await Task.sleep(until: sentAt + Self.keyboardHideDuration)
                replyGeometry.awaitedFrame = nil
                let scrollsToHeader = reply.rootID == nil && !replyGeometry.isHeaderReachable
                withAnimation(.smooth) {
                    store.insertSentReply(reply, postID: post.id)
                    pinnedReplyIDs.insert(reply.id)
                    if scrollsToHeader {
                        proxy.scrollTo(Self.headerRowID, anchor: .top)
                    } else {
                        awaitedReplyID = reply.id
                    }
                } completion: {
                    revealSentReply(reply.id, proxy: proxy)
                }
            } catch {
                withAnimation(.smooth) {
                    if draft.isEmpty { draft = text }
                    replyTarget = target
                }
                guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
                sendError = error.localizedDescription
            }
        }
    }

    private func revealSentReply(_ replyID: Int, proxy: ScrollViewProxy) {
        guard awaitedReplyID == replyID else { return }
        awaitedReplyID = nil
        let viewport = replyGeometry.viewport
        if let frame = replyGeometry.awaitedFrame, !viewport.isEmpty {
            if frame.minY >= viewport.minY - 1, frame.maxY <= viewport.maxY + 1 { return }
            let anchor: UnitPoint = frame.midY < viewport.midY ? .top : .bottom
            withAnimation(.smooth) { proxy.scrollTo(replyID, anchor: anchor) }
        } else {
            withAnimation(.smooth) { proxy.scrollTo(replyID, anchor: .bottom) }
        }
    }
}

private struct FeedPostHero: View {
    let post: FeedPost
    let store: FeedStore
    let onReply: () -> Void
    let onEdit: () -> Void
    let onReport: (ReportContext) -> Void

    @StateObject private var photoGallery = PhotoGalleryPresentation()
    @State private var reactionsBar = ReactionsBarHandle()
    @State private var menu = FeedCardMenuTrigger()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
                .padding(.bottom, 2)
            FeedPostBody(post: post, store: store, photoGallery: photoGallery, isDetail: true)
            meta
            FeedPostActions(
                post: post,
                reactionsBar: reactionsBar,
                onToggleReaction: { store.toggleReaction($0, postID: post.id) },
                onAddReaction: { menu() },
                onReply: onReply
            )
        }
        .padding(.horizontal, FeedMetrics.rowInset)
        .padding(.top, 12)
        .padding(.bottom, 20)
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

    private var header: some View {
        HStack(spacing: FeedMetrics.columnSpacing) {
            FeedAuthorAvatar(author: post.author, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(post.author.name)
                        .font(.headline)
                        .lineLimit(1)
                    if post.author.isOfficial {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.subheadline)
                            .foregroundStyle(.tint)
                            .accessibilityLabel("Официальный аккаунт")
                    }
                }
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !store.isMine(post.author) {
                followButton
            }
        }
    }

    private var subtitle: String {
        [post.author.username.map { "@\($0)" }, post.author.group]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var followButton: some View {
        let author = post.author
        return FeedFollowButton(isFollowing: store.isFollowing(author)) {
            store.toggleFollow(author)
        }
    }

    private var meta: some View {
        HStack(spacing: 4) {
            Text("\(WallDateLabel.text(for: post.createdAt))\(post.editedAt != nil ? " · изменено" : "") · \(FeedFormat.count(post.views)) \(FeedFormat.plural(post.views, "просмотр", "просмотра", "просмотров")) ·")
            Image(systemName: post.audience.symbol)
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(post.audience.title)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .accessibilityElement(children: .combine)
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

private struct FeedReplyRow: View {
    let reply: FeedReply
    let post: FeedPost
    let store: FeedStore
    let isNested: Bool
    let isHighlighted: Bool
    let onReply: () -> Void
    let onShowReply: (Int) -> Void
    let onReport: (ReportContext) -> Void

    @State private var reactionsBar = ReactionsBarHandle()
    @State private var menu = FeedCardMenuTrigger()
    @State private var reactionsReveal = ListRowHeightReveal()
    @State private var showsReactions: Bool
    @State private var reactionsWidth: CGFloat = 0

    init(
        reply: FeedReply,
        post: FeedPost,
        store: FeedStore,
        isNested: Bool,
        isHighlighted: Bool,
        onReply: @escaping () -> Void,
        onShowReply: @escaping (Int) -> Void,
        onReport: @escaping (ReportContext) -> Void
    ) {
        self.reply = reply
        self.post = post
        self.store = store
        self.isNested = isNested
        self.isHighlighted = isHighlighted
        self.onReply = onReply
        self.onShowReply = onShowReply
        self.onReport = onReport
        _showsReactions = State(initialValue: !reply.reactions.isEmpty)
    }

    private static let replyLinkScheme = "feed-reply"

    private var topPadding: CGFloat { isNested ? 4 : 16 }
    private var bottomPadding: CGFloat { 4 }
    private var columnSpacing: CGFloat { isNested ? 2 : 4 }
    private var reactionsTopPadding: CGFloat { columnSpacing + 4 }

    var body: some View {
        HStack(alignment: .top, spacing: FeedMetrics.columnSpacing) {
            FeedAuthorAvatar(author: reply.author, size: FeedMetrics.replyAvatarSize)
                .frame(width: isNested ? FeedMetrics.replyAvatarSize : FeedMetrics.avatarSize)
                .padding(.top, topPadding)

            VStack(alignment: .leading, spacing: columnSpacing) {
                FeedAuthorLine(author: reply.author, date: reply.createdAt, isPostAuthor: reply.author.id == post.author.id)
                VStack(alignment: .leading, spacing: 0) {
                    Text(text)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.openURL, OpenURLAction { url in
                            if url.scheme == Self.replyLinkScheme,
                               let id = url.absoluteString.split(separator: ":").last.flatMap({ Int($0) }) {
                                onShowReply(id)
                                return .handled
                            }
                            return MainActor.assumeIsolated { WallPostText.open(url) }
                        })
                    reactions
                }
                if post.acceptsReplies {
                    Button("Ответить", action: onReply)
                        .buttonStyle(.feedPress)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 32)
                }
            }
            .padding(.top, topPadding)
            .padding(.bottom, bottomPadding)
            .padding(.bottom, post.acceptsReplies ? -6 : 0)
        }
        .padding(.leading, isNested ? FeedMetrics.textLeading : FeedMetrics.rowInset)
        .padding(.trailing, FeedMetrics.rowInset)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            Rectangle()
                .fill(Color.accentColor.opacity(isHighlighted ? 0.12 : 0))
                .accessibilityHidden(true)
        }
        .reactionDoubleTap(
            isEnabled: true,
            mine: { [reactions = reply.reactions] in reactions.mine },
            toggle: { [store, postID = post.id, replyID = reply.id] in
                store.toggleReaction($0, postID: postID, replyID: replyID)
            }
        )
        .feedCardMenu(trigger: menu) { menuContent }
    }

    private var reactions: some View {
        ReactionsBar(
            reactions: reply.reactions,
            isInteractive: true,
            showsAddButton: false,
            handle: reactionsBar,
            onToggle: { store.toggleReaction($0, postID: post.id, replyID: reply.id) },
            onAddReaction: {}
        )
        .padding(.top, reactionsTopPadding)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { reactionsWidth = $0 }
        .revealedHeight(reactionsReveal)
        .frame(height: showsReactions ? nil : 0, alignment: .top)
        .clipShape(Rectangle().inset(by: showsReactions ? -1000 : 0))
        .onChange(of: reply.reactions) { old, new in
            let from = reactionsHeight(old)
            let to = reactionsHeight(new)
            guard abs(from - to) > 0.5 else { return }
            if !new.isEmpty { showsReactions = true }
            reactionsReveal.run(from: from, to: to, onFinish: {
                showsReactions = !new.isEmpty
            })
        }
    }

    private func reactionsHeight(_ reactions: ReactionSummary) -> CGFloat {
        guard !reactions.isEmpty else { return 0 }
        let width = reactionsWidth > 0 ? reactionsWidth : .greatestFiniteMagnitude
        let bar = ReactionsBarView.measure(items: ReactionsBar.items(from: reactions), showsAddButton: false, width: width)
        return reactionsTopPadding + bar.size.height
    }

    private var text: AttributedString {
        let body = WallPostText.attributed(reply.body)
        guard let addressee = reply.replyTo,
              let link = URL(string: "\(Self.replyLinkScheme):\(addressee.replyID)") else {
            return body
        }
        var mention = AttributedString(addressee.mention)
        mention.link = link
        mention.font = .body.weight(.medium)
        return mention + AttributedString(" ") + body
    }

    private var menuContent: FeedCardMenuContent {
        let store = store
        let postID = post.id
        let replyID = reply.id
        var actions: [ChatContextMenuAction] = []
        if post.acceptsReplies {
            actions.append(ChatContextMenuAction(title: "Ответить", systemImage: "arrowshape.turn.up.left", handler: onReply))
        }
        let body = reply.body
        actions.append(ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
            UIPasteboard.general.string = body
        })
        if store.isMine(reply.author) || post.capabilities.isMine || post.capabilities.isModerator {
            actions.append(ChatContextMenuAction(title: "Удалить", systemImage: "trash", isDestructive: true) {
                withAnimation(.smooth) { store.deleteReply(postID: postID, replyID: replyID) }
            })
        }
        if !store.isMine(reply.author) {
            let context = FeedReport.replyContext(reply, postID: postID)
            let onReport = onReport
            actions.append(ChatContextMenuAction(title: "Пожаловаться", systemImage: "exclamationmark.bubble", isDestructive: true) {
                onReport(context)
            })
        }
        return FeedCardMenuContent(
            reactions: .init(
                chosen: reply.reactions.mine,
                toggle: { store.toggleReaction($0, postID: postID, replyID: replyID) },
                bar: reactionsBar
            ),
            actions: actions
        )
    }
}

@MainActor
private final class ReplyListKeyboard: NSObject {
    var barHeight: CGFloat = 0
    var targetID: Int? {
        didSet { applyPlateInset() }
    }
    var targetFrame: (id: Int, frame: CGRect)?
    var plateHeight: CGFloat = 0 {
        didSet { applyPlateInset() }
    }

    private weak var scrollView: UIScrollView?
    private var keyboardTop: CGFloat?
    private var panStartedWithKeyboard = false
    private var observer: (any NSObjectProtocol)?

    override init() {
        super.init()
        observer = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let begin = (info?[UIResponder.keyboardFrameBeginUserInfoKey] as? CGRect) ?? .zero
            let end = (info?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            let duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0
            let curve = (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
            MainActor.assumeIsolated {
                self?.keyboardWillChange(begin: begin, end: end, duration: duration, curve: curve)
            }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(handlePan(_:)))
        self.scrollView = scrollView
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(handlePan(_:)))
        applyPlateInset()
    }

    private func keyboardWillChange(begin: CGRect, end: CGRect, duration: TimeInterval, curve: UInt) {
        guard let scrollView, let window = scrollView.window else {
            keyboardTop = nil
            return
        }
        let wasShown = keyboardTop != nil
        let beginTop = Self.top(of: window.convert(begin, from: window.screen.coordinateSpace), in: window)
        let endTop = Self.top(of: window.convert(end, from: window.screen.coordinateSpace), in: window)
        keyboardTop = endTop
        guard let endTop else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.keyboardTop == endTop else { return }
            let shift: CGFloat
            if !wasShown, self.currentTargetFrame != nil {
                shift = self.shiftRevealingTarget(keyboardTop: endTop)
            } else {
                guard scrollView.contentOffset.y > -scrollView.adjustedContentInset.top + 0.5 else { return }
                shift = self.visibleBottom(keyboardTop: beginTop, in: window) - self.visibleBottom(keyboardTop: endTop, in: window)
            }
            self.scroll(by: shift) { animations in
                UIView.animate(
                    withDuration: max(duration, 0.25),
                    delay: 0,
                    options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState],
                    animations: animations
                )
            }
        }
    }

    private func applyPlateInset() {
        guard let scrollView else { return }
        let inset = targetID == nil ? 0 : plateHeight
        let delta = inset - scrollView.contentInset.bottom
        guard abs(delta) > 0.5 else { return }
        guard delta < 0 else {
            scrollView.contentInset.bottom = inset
            return
        }
        let adjusted = scrollView.adjustedContentInset
        let maxOffset = max(-adjusted.top, scrollView.contentSize.height + adjusted.bottom + delta - scrollView.bounds.height)
        UIView.animate(
            withDuration: 0.35,
            delay: 0,
            usingSpringWithDamping: 1,
            initialSpringVelocity: 0,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            scrollView.contentInset.bottom = inset
            if scrollView.contentOffset.y > maxOffset { scrollView.contentOffset.y = maxOffset }
        }
    }

    func revealTargetAboveKeyboard() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let keyboardTop = self.keyboardTop else { return }
            let shift = self.shiftRevealingTarget(keyboardTop: keyboardTop)
            self.scroll(by: shift) { animations in
                UIView.animate(
                    withDuration: 0.35,
                    delay: 0,
                    usingSpringWithDamping: 1,
                    initialSpringVelocity: 0,
                    options: [.beginFromCurrentState, .allowUserInteraction],
                    animations: animations
                )
            }
        }
    }

    private func shiftRevealingTarget(keyboardTop: CGFloat) -> CGFloat {
        guard let scrollView, let window = scrollView.window, let frame = currentTargetFrame else { return 0 }
        let visibleTop = scrollView.convert(scrollView.bounds, to: window).minY + scrollView.adjustedContentInset.top
        let overlap = frame.maxY + 8 - visibleBottom(keyboardTop: keyboardTop, in: window)
        guard overlap > 0 else { return 0 }
        return min(overlap, max(0, frame.minY - visibleTop))
    }

    private func scroll(by shift: CGFloat, animate: (@escaping () -> Void) -> Void) {
        guard let scrollView, let window = scrollView.window, shift > 0.5 else { return }
        let visible = scrollView.convert(scrollView.bounds, to: window)
        let bottom = visibleBottom(keyboardTop: keyboardTop, in: window)
        let maxOffset = visible.minY + scrollView.contentSize.height - bottom
        let target = min(scrollView.contentOffset.y + shift, maxOffset)
        guard target > scrollView.contentOffset.y + 0.5 else { return }
        animate { scrollView.contentOffset.y = target }
    }

    private var currentTargetFrame: CGRect? {
        guard let targetFrame, targetFrame.id == targetID else { return nil }
        return targetFrame.frame
    }

    private func visibleBottom(keyboardTop: CGFloat?, in window: UIWindow) -> CGFloat {
        let resting = window.bounds.maxY - window.safeAreaInsets.bottom
        return min(keyboardTop ?? resting, resting) - barHeight - (targetID == nil ? 0 : plateHeight)
    }

    private static func top(of keyboard: CGRect, in window: UIWindow) -> CGFloat? {
        keyboard.minY < window.bounds.maxY - 0.5 && !keyboard.isEmpty ? keyboard.minY : nil
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard let scrollView else { return }
        switch pan.state {
        case .began:
            panStartedWithKeyboard = keyboardTop != nil
        case .ended:
            defer { panStartedWithKeyboard = false }
            guard panStartedWithKeyboard,
                  pan.translation(in: scrollView).y > 0,
                  scrollView.isDecelerating,
                  !isOverscrolled(scrollView)
            else { return }
            scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        default:
            panStartedWithKeyboard = false
        }
    }

    private func isOverscrolled(_ scrollView: UIScrollView) -> Bool {
        let insets = scrollView.adjustedContentInset
        let minOffset = -insets.top
        let maxOffset = max(minOffset, scrollView.contentSize.height + insets.bottom - scrollView.bounds.height)
        let offset = scrollView.contentOffset.y
        return offset < minOffset - 0.5 || offset > maxOffset + 0.5
    }
}

private struct EnclosingScrollViewFinder: UIViewRepresentable {
    let onFind: (UIScrollView) -> Void

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.onFind = onFind
        return view
    }

    func updateUIView(_ uiView: FinderView, context: Context) {
        uiView.onFind = onFind
    }

    final class FinderView: UIView {
        var onFind: ((UIScrollView) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            let scrollView = sequence(first: superview, next: { $0?.superview })
                .lazy
                .compactMap { $0 as? UIScrollView }
                .first
            if let scrollView { onFind?(scrollView) }
        }
    }
}

private struct FeedFieldBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

private struct FeedReplyPlateTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: phase.isIdentity)
            .offset(y: phase.isIdentity ? 0 : 16)
    }
}

private struct FeedReplyTargetBackground: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .background(Color(.systemBackground), in: shape)
        } else {
            content
                .background(Color(.secondarySystemBackground), in: shape)
        }
    }
}

private struct KeyboardLayoutFollower: UIViewRepresentable {
    @MainActor
    final class Handle {
        fileprivate var isArmed = false

        func armForNextChange() {
            isArmed = true
        }
    }

    let handle: Handle

    func makeUIView(context: Context) -> FollowerView {
        let view = FollowerView()
        view.handle = handle
        return view
    }

    func updateUIView(_ uiView: FollowerView, context: Context) {
        uiView.handle = handle
    }

    final class FollowerView: UIView {
        var handle: Handle?
        private var observer: (any NSObjectProtocol)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            observer = NotificationCenter.default.addObserver(
                forName: UIResponder.keyboardWillChangeFrameNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let info = notification.userInfo
                let duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0
                let curve = (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
                MainActor.assumeIsolated { self?.follow(duration: duration, curve: curve) }
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }

        private func follow(duration: TimeInterval, curve: UInt) {
            guard let handle, handle.isArmed else { return }
            handle.isArmed = false
            guard duration > 0, let window else { return }
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState]
            ) {
                window.setNeedsLayout()
                window.layoutIfNeeded()
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func replyBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .bottom)
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    bar().background(alignment: .bottom) { ReplyBarFade() }
                }
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                bar().background(.bar)
            }
        }
    }
}

private struct ReplyBarFade: View {
    @State private var homeIndicatorHeight: CGFloat = 0

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Color(.systemBackground).opacity(0), location: 0),
                .init(color: Color(.systemBackground).opacity(0.85), location: 0.45),
                .init(color: Color(.systemBackground), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .padding(.bottom, -homeIndicatorHeight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .background(WindowSafeAreaReader { homeIndicatorHeight = $0.bottom })
    }
}

private struct WindowSafeAreaReader: UIViewRepresentable {
    let onChange: (UIEdgeInsets) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: ReaderView, context: Context) {
        uiView.onChange = onChange
    }

    final class ReaderView: UIView {
        var onChange: ((UIEdgeInsets) -> Void)?
        private var reported: UIEdgeInsets?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        private func report() {
            guard let insets = window?.safeAreaInsets, insets != reported else { return }
            reported = insets
            let onChange = onChange
            DispatchQueue.main.async { onChange?(insets) }
        }
    }
}

@MainActor
final class FeedPostLiveSubscription {
    private nonisolated let socket = UserMessagingWebSocketClient.shared
    private nonisolated let subscriberID = UUID()
    private var isSubscribed = false

    func start(postID: Int, store: FeedStore, reload: @escaping @MainActor () async -> Void) {
        guard !isSubscribed, FeedBackendFactory.make().isLive else { return }
        isSubscribed = true
        socket.registerTopicSubscriber(
            id: subscriberID,
            topics: ["feed-post:\(postID)"],
            handler: { _, data in
                await MainActor.run {
                    guard let event = FeedPostEvent.decode(from: data, postID: postID) else { return }
                    store.apply(event, postID: postID)
                }
            },
            onResubscribed: {
                await reload()
            }
        )
    }

    func stop() {
        guard isSubscribed else { return }
        isSubscribed = false
        socket.removeTopicSubscriber(id: subscriberID)
    }

    deinit {
        socket.removeTopicSubscriber(id: subscriberID)
    }
}
