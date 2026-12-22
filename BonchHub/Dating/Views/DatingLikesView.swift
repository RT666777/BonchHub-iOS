import SwiftUI

struct DatingLikesView: View {
    let model: DatingRootModel

    @State private var store = DatingStore.shared
    @State private var openedLike: DatingIncomingLike?
    @State private var openedMatch: DatingMatch?
    @State private var isSentPresented = false
    @State private var chatPeerID: String?
    @State private var dismissCandidate: DatingIncomingLike?

    private var isEmpty: Bool {
        store.likes.isEmpty && store.matches.isEmpty && store.sentLikes.isEmpty
    }

    var body: some View {
        Group {
            switch store.likesState {
            case .loading:
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            case let .failed(message):
                ContentUnavailableView {
                    Label("Лайки не загрузились", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Повторить") { Task { await store.reloadLikes() } }
                        .datingProminentButtonStyle()
                }
                .transition(.opacity)
            case .loaded:
                if isEmpty {
                    empty
                        .transition(.opacity)
                } else {
                    list
                        .transition(.opacity)
                }
            }
        }
        .animation(.smooth, value: isEmpty)
        .animation(.smooth(duration: 0.3), value: store.likesState)
        .navigationDestination(item: $openedLike) { like in
            DatingLikeDetailView(like: like)
        }
        .navigationDestination(item: $openedMatch) { match in
            DatingProfileScreen(profile: match.profile, writePeerID: match.peerUserID)
        }
        .navigationDestination(isPresented: $isSentPresented) {
            DatingSentLikesView()
        }
        .datingChatOpener($chatPeerID)
    }

    private var list: some View {
        let own = store.ownPreview
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if !store.matches.isEmpty {
                    sectionHeader("Взаимно", count: store.matches.count)
                    DatingMatchesRail(
                        matches: store.matches,
                        onWrite: { chatPeerID = $0.peerUserID },
                        onOpenProfile: { openedMatch = $0 }
                    )
                    .padding(.bottom, 4)
                }
                if !store.sentLikes.isEmpty {
                    Button {
                        isSentPresented = true
                    } label: {
                        DatingSentLikesEntry(sentLikes: store.sentLikes)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 4)
                }
                if !store.matches.isEmpty || !store.sentLikes.isEmpty {
                    sectionHeader("Вас лайкнули", count: store.likes.count)
                }
                if store.likes.isEmpty {
                    incomingPlaceholder
                }
                ForEach(store.likes) { like in
                    Button {
                        openedLike = like
                    } label: {
                        DatingLikeRow(like: like, own: own)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Пропустить", systemImage: "xmark", role: .destructive) {
                            dismissCandidate = like
                        }
                    }
                    .datingDismissConfirmation(Binding(
                        get: { dismissCandidate?.id == like.id ? dismissCandidate : nil },
                        set: { dismissCandidate = $0 }
                    ))
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .animation(.smooth, value: store.likes.map(\.id))
            .animation(.smooth, value: store.matches.map(\.id))
            .animation(.smooth, value: store.sentLikes.map(\.id))
        }
        .refreshable { await store.reloadLikes() }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.title3.bold())
            if count > 0 {
                Text("\(count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.top, 8)
        .accessibilityAddTraits(.isHeader)
    }

    private var incomingPlaceholder: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart")
                .font(.title3)
                .foregroundStyle(Color.datingAccent)
            Text("Новых пока нет.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
    }

    private var empty: some View {
        ScrollView {
            emptyContent
                .containerRelativeFrame(.vertical)
        }
        .refreshable { await store.reloadLikes() }
    }

    private var emptyContent: some View {
        ContentUnavailableView {
            Label("Пока лайков нет", systemImage: "heart")
        } description: {
            Text("Анкеты с ответами на вопросы лайкают чаще.")
        } actions: {
            Button("К моей анкете") { model.isSettingsPresented = true }
                .datingGlassButtonStyle()
                .controlSize(.large)
        }
    }
}

struct DatingLikeRow: View {
    let like: DatingIncomingLike
    let own: DatingProfile?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Color.clear
                    .frame(width: 64, height: 80)
                    .overlay { DatingPhotoView(photo: like.profile.mainPhoto) }
                    .clipShape(.rect(cornerRadius: DatingMetrics.thumbRadius))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("\(like.profile.firstName), \(like.profile.age)")
                            .font(.headline)
                        if like.profile.isVerifiedStudent {
                            DatingVerifiedBadge(compact: true)
                                .foregroundStyle(.blue)
                        }
                    }
                    DatingModeLabel(mode: like.mode)
                        .foregroundStyle(.secondary)
                    Text(DatingFormat.relative(like.createdAt))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 0)

                if like.isNew {
                    Circle()
                        .fill(Color.datingAccent)
                        .frame(width: 10, height: 10)
                        .accessibilityLabel("Новая")
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            DatingLikeContext(caption: targetCaption, profile: own, target: like.target, comment: like.comment)
        }
        .padding(16)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
        .contentShape(.rect(cornerRadius: DatingMetrics.cardRadius))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Открыть анкету")
    }

    private var targetCaption: String {
        switch like.target {
        case .photo: return "Лайк на ваше фото"
        case .prompt: return "Лайк на ваш ответ"
        }
    }
}

struct DatingLikeContext: View {
    let caption: String
    let profile: DatingProfile?
    let target: DatingLikeTarget
    var comment: String?
    var isOwnComment = false
    var hidesPhoto = false

    var body: some View {
        if target.isPhoto {
            HStack(alignment: .center, spacing: 12) {
                if let profile, !hidesPhoto {
                    DatingTargetPreview(profile: profile, target: target, style: .compact)
                }
                VStack(alignment: .leading, spacing: 6) {
                    captionText
                    bubble
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                captionText
                if let profile {
                    DatingTargetPreview(profile: profile, target: target, style: .compact)
                }
                bubble
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var captionText: some View {
        Text(caption)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var bubble: some View {
        if let comment {
            DatingCommentBubble(text: comment, isOwn: isOwnComment)
        }
    }
}

extension View {
    func datingDismissConfirmation(
        _ candidate: Binding<DatingIncomingLike?>,
        onDismissed: @escaping (DatingIncomingLike) -> Void = { _ in }
    ) -> some View {
        confirmationDialog(
            "Пропустить лайк?",
            isPresented: Binding(
                get: { candidate.wrappedValue != nil },
                set: { if !$0 { candidate.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: candidate.wrappedValue
        ) { like in
            Button("Пропустить", role: .destructive) {
                Task {
                    await DatingStore.shared.dismiss(like)
                    onDismissed(like)
                }
            }
        } message: { like in
            Text("Лайк пропадёт из списка, вернуть его не получится. \(like.profile.firstName) об этом не узнает.")
        }
    }
}

struct DatingCommentBubble: View {
    let text: String
    var isOwn = false

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(isOwn ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                isOwn ? AnyShapeStyle(Color.datingAccent.gradient) : AnyShapeStyle(Color(UIColor.tertiarySystemFill)),
                in: UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: isOwn ? 18 : 6,
                    bottomTrailingRadius: isOwn ? 6 : 18,
                    topTrailingRadius: 18
                )
            )
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(isOwn ? "Ваш комментарий: \(text)" : "Комментарий: \(text)")
    }
}

struct DatingLikeDetailView: View {
    let like: DatingIncomingLike

    @State private var store = DatingStore.shared
    @State private var isResponding = false
    @State private var photoRequest: DatingPhotoViewerRequest?
    @State private var reportContext: ReportContext?
    @State private var showsBlockConfirmation = false
    @State private var dismissCandidate: DatingIncomingLike?
    @Namespace private var photoNamespace
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            content(proxy: proxy)
        }
    }

    private func content(proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(spacing: DatingMetrics.blockSpacing) {
                summary
                DatingProfileCard(
                    profile: like.profile,
                    sharedInterestIDs: Set(store.own?.content.interestIDs ?? []),
                    onOpenPhoto: { index in
                        photoRequest = DatingPhotoViewerRequest(photos: like.profile.photos, index: index)
                    },
                    photoNamespace: photoNamespace
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
        }
        .datingBottomEdge()
        .winterBackground()
        .navigationTitle(like.profile.firstName)
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarAlongsideTransition()
        .tint(.datingAccent)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Пожаловаться", systemImage: "exclamationmark.bubble") {
                        reportContext = ReportContext(
                            subject: "Жалоба на анкету знакомств",
                            locationType: "dating_profile",
                            locationId: like.profile.id,
                            metadata: [
                                "profile_user_id": .string(like.profile.id),
                                "first_name": .string(like.profile.firstName),
                                "screen": .string("dating_likes"),
                            ],
                            descriptionPlaceholder: "Что не так с этой анкетой?",
                            footerText: "Жалоба уйдёт модератору.",
                            successMessage: "Спасибо, модератор проверит анкету."
                        )
                    }
                    Button("Заблокировать", systemImage: "hand.raised", role: .destructive) {
                        showsBlockConfirmation = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Ещё")
            }
        }
        .datingBar(edge: .bottom) { actions }
        .datingPhotoViewer($photoRequest, in: photoNamespace, scrollProxy: proxy)
        .sheet(item: $reportContext) { context in
            ReportSheet(context: context)
        }
        .confirmationDialog("Заблокировать анкету?", isPresented: $showsBlockConfirmation, titleVisibility: .visible) {
            Button("Заблокировать", role: .destructive) {
                Task {
                    await store.block(like.profile)
                    dismiss()
                }
            }
        } message: {
            Text("Лайк пропадёт. Вы и \(like.profile.firstName) больше не увидите друг друга в знакомствах.")
        }
    }

    private var summary: some View {
        DatingLikeContext(
            caption: like.target.isPhoto ? "Лайк на ваше фото" : "Лайк на ваш ответ",
            profile: store.ownPreview,
            target: like.target,
            comment: like.comment
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                dismissCandidate = like
            } label: {
                Label("Пропустить", systemImage: "xmark")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 24)
            }
            .datingGlassButtonStyle()
            .datingDismissConfirmation($dismissCandidate) { _ in dismiss() }

            Button {
                Task {
                    isResponding = true
                    let responded = await store.respond(to: like)
                    isResponding = false
                    if responded { dismiss() }
                }
            } label: {
                HStack(spacing: 8) {
                    DatingButtonIcon(systemImage: "heart.fill", isBusy: isResponding)
                    Text("Взаимно")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .datingProminentButtonStyle()
            .tint(.datingAccent)
        }
        .controlSize(.extraLarge)
        .allowsHitTesting(!isResponding)
        .datingGlassGroup(spacing: 12)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

extension DatingLikeTarget {
    var isPhoto: Bool {
        if case .photo = self { return true }
        return false
    }
}
