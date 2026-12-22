import SwiftUI

private struct DatingChatOpener: ViewModifier {
    @Binding var peerUserID: String?
    var isBusy: Binding<Bool>?

    @State private var store = DatingStore.shared
    @State private var showsDemoNotice = false
    @EnvironmentObject private var messaging: UserMessagingStore
    @AppStorage("lastUserId") private var currentUserId = ""

    func body(content: Content) -> some View {
        content
            .task(id: peerUserID) {
                guard let peerUserID else { return }
                isBusy?.wrappedValue = true
                defer {
                    self.peerUserID = nil
                    isBusy?.wrappedValue = false
                }
                guard DatingBackendFactory.opensRealChats else {
                    showsDemoNotice = true
                    return
                }
                guard let route = await store.chatRoute(to: peerUserID, messaging: messaging, currentUserID: currentUserId) else {
                    return
                }
                UserMessagingChatOverlayCoordinator.shared.presentChat(store: messaging, route: route)
            }
            .alert("Это демо-анкета", isPresented: $showsDemoNotice) {
                Button("Понятно", role: .cancel) { }
            } message: {
                Text("Написать пользователям из демонстрационных анкет нельзя.")
            }
    }
}

extension View {
    func datingChatOpener(_ peerUserID: Binding<String?>, isBusy: Binding<Bool>? = nil) -> some View {
        modifier(DatingChatOpener(peerUserID: peerUserID, isBusy: isBusy))
    }
}

struct DatingMatchesRail: View {
    let matches: [DatingMatch]
    let onWrite: (DatingMatch) -> Void
    let onOpenProfile: (DatingMatch) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(matches) { match in
                    Button {
                        onOpenProfile(match)
                    } label: {
                        tile(match)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Написать", systemImage: "bubble.left") { onWrite(match) }
                        Button("Анкета", systemImage: "person.crop.rectangle") { onOpenProfile(match) }
                    } preview: {
                        DatingPhotoView(photo: match.profile.mainPhoto)
                            .frame(width: 240, height: 300)
                    }
                    .accessibilityLabel(DatingFormat.nameLine(match.profile))
                    .accessibilityHint("Открыть анкету")
                    .accessibilityAction(named: "Написать") { onWrite(match) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .padding(.horizontal, -16)
        .transition(.opacity)
    }

    private func tile(_ match: DatingMatch) -> some View {
        VStack(spacing: 6) {
            Color.clear
                .frame(width: 76, height: 95)
                .overlay { DatingPhotoView(photo: match.profile.mainPhoto) }
                .clipShape(.rect(cornerRadius: DatingMetrics.innerRadius))
            Text(match.profile.firstName)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .frame(width: 80)
        }
        .padding(.bottom, 2)
        .contentShape(.rect)
    }
}

struct DatingSentLikesEntry: View {
    let sentLikes: [DatingSentLike]

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                ForEach(Array(sentLikes.prefix(3).enumerated().reversed()), id: \.element.id) { index, like in
                    DatingPhotoView(photo: like.profile.mainPhoto)
                        .frame(width: 36, height: 36)
                        .clipShape(.circle)
                        .overlay { Circle().strokeBorder(DatingMetrics.cardFill, lineWidth: 2) }
                        .offset(x: CGFloat(index) * 16)
                }
            }
            .frame(width: 36 + CGFloat(min(sentLikes.count, 3) - 1) * 16, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text("Ваши лайки")
                    .font(.headline)
                Text(DatingFormat.waitingForAnswer(sentLikes.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
        .contentShape(.rect(cornerRadius: DatingMetrics.cardRadius))
        .accessibilityElement(children: .combine)
    }
}

struct DatingSentLikesView: View {
    @State private var store = DatingStore.shared
    @State private var openedLike: DatingSentLike?
    @State private var withdrawCandidate: DatingSentLike?

    var body: some View {
        Group {
            if store.sentLikes.isEmpty {
                ContentUnavailableView(
                    "Пока пусто",
                    systemImage: "heart",
                    description: Text("Здесь будут лайки, на которые ещё не ответили.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.sentLikes) { like in
                            Button {
                                openedLike = like
                            } label: {
                                DatingSentLikeRow(like: like)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Отменить лайк", systemImage: "heart.slash", role: .destructive) {
                                    withdrawCandidate = like
                                }
                            }
                            .accessibilityAction(named: "Отменить лайк") { withdrawCandidate = like }
                            .datingWithdrawConfirmation(Binding(
                                get: { withdrawCandidate?.id == like.id ? withdrawCandidate : nil },
                                set: { withdrawCandidate = $0 }
                            ))
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                        }
                        Text("Если лайк окажется взаимным, человек появится во «Взаимно» и ему можно будет написать.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                    .animation(.smooth, value: store.sentLikes.map(\.id))
                }
                .refreshable { await store.reloadConnections() }
            }
        }
        .winterBackground()
        .navigationTitle("Ваши лайки")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarAlongsideTransition()
        .tint(.datingAccent)
        .navigationDestination(item: $openedLike) { like in
            DatingProfileScreen(profile: like.profile, sentLike: like)
        }
    }
}

struct DatingSentLikeRow: View {
    let like: DatingSentLike

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Color.clear
                    .frame(width: 64, height: 80)
                    .overlay { DatingPhotoView(photo: like.profile.mainPhoto) }
                    .clipShape(.rect(cornerRadius: DatingMetrics.thumbRadius))
                VStack(alignment: .leading, spacing: 4) {
                    Text(DatingFormat.nameLine(like.profile))
                        .font(.headline)
                    DatingModeLabel(mode: like.mode)
                        .foregroundStyle(.secondary)
                    Text(DatingFormat.relative(like.createdAt))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            DatingLikeContext(
                caption: caption,
                profile: like.profile,
                target: like.target,
                comment: like.comment,
                isOwnComment: true,
                hidesPhoto: isMainPhotoLiked
            )
        }
        .padding(16)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
        .contentShape(.rect(cornerRadius: DatingMetrics.cardRadius))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Открыть анкету")
    }

    private var isMainPhotoLiked: Bool {
        if case let .photo(id) = like.target { return id == like.profile.mainPhoto?.id }
        return false
    }

    private var caption: String {
        if isMainPhotoLiked { return "Вы лайкнули главное фото" }
        return like.target.isPhoto ? "Вы лайкнули фото" : "Вы лайкнули ответ"
    }
}

extension View {
    func datingWithdrawConfirmation(
        _ candidate: Binding<DatingSentLike?>,
        onWithdrawn: @escaping (DatingSentLike) -> Void = { _ in }
    ) -> some View {
        confirmationDialog(
            "Отменить лайк?",
            isPresented: Binding(
                get: { candidate.wrappedValue != nil },
                set: { if !$0 { candidate.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: candidate.wrappedValue
        ) { like in
            Button("Отменить лайк", role: .destructive) {
                onWithdrawn(like)
                Task { await DatingStore.shared.withdraw(like) }
            }
        } message: { like in
            Text("\(like.profile.firstName) его не увидит. Лайк в дневной лимит не вернётся, а анкета больше не появится в ленте.")
        }
    }
}

struct DatingProfileScreen: View {
    let profile: DatingProfile
    var writePeerID: String?
    var sentLike: DatingSentLike?

    @State private var store = DatingStore.shared
    @State private var photoRequest: DatingPhotoViewerRequest?
    @State private var withdrawCandidate: DatingSentLike?
    @State private var chatPeerID: String?
    @State private var isOpeningChat = false
    @Namespace private var photoNamespace
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                DatingProfileCard(
                    profile: profile,
                    sharedInterestIDs: Set(store.own?.content.interestIDs ?? []),
                    onOpenPhoto: { index in
                        photoRequest = DatingPhotoViewerRequest(photos: profile.photos, index: index)
                    },
                    photoNamespace: photoNamespace
                )
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .datingBottomEdge()
            .datingPhotoViewer($photoRequest, in: photoNamespace, scrollProxy: proxy)
        }
        .winterBackground()
        .navigationTitle(profile.firstName)
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarAlongsideTransition()
        .tint(.datingAccent)
        .datingChatOpener($chatPeerID, isBusy: $isOpeningChat)
        .datingBar(edge: .bottom) {
            if let writePeerID {
                Button {
                    chatPeerID = writePeerID
                } label: {
                    HStack(spacing: 8) {
                        DatingButtonIcon(systemImage: "bubble.left.fill", isBusy: isOpeningChat)
                        Text("Написать")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 24)
                }
                .datingProminentButtonStyle()
                .controlSize(.extraLarge)
                .tint(.datingAccent)
                .allowsHitTesting(!isOpeningChat)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            } else if let sentLike {
                Button {
                    withdrawCandidate = sentLike
                } label: {
                    Label("Отменить лайк", systemImage: "heart.slash")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
                .datingGlassButtonStyle()
                .controlSize(.extraLarge)
                .datingWithdrawConfirmation($withdrawCandidate) { _ in dismiss() }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }
}
