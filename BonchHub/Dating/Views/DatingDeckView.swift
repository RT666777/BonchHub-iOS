import SwiftUI

struct DatingDeckView: View {
    let model: DatingRootModel

    @State private var store = DatingStore.shared
    @State private var likeRequest: LikeRequest?
    @State private var sentLike: LikeRequest?
    @State private var photoRequest: DatingPhotoViewerRequest?
    @State private var reportContext: ReportContext?
    @State private var blockCandidate: DatingProfile?
    @Namespace private var photoNamespace
    @Namespace private var controlsNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct LikeRequest: Identifiable, Equatable {
        let profile: DatingProfile
        let target: DatingLikeTarget
        var id: String { profile.id }
    }

    var body: some View {
        ZStack {
            switch store.deckState {
            case .loading:
                ProgressView()
                    .controlSize(.large)
                    .transition(.opacity)
            case let .failed(message):
                ContentUnavailableView {
                    Label("Анкеты не загрузились", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Повторить") { Task { await store.reloadDeck() } }
                        .datingProminentButtonStyle()
                }
                .transition(.opacity)
            case .loaded:
                if let profile = store.deck.first {
                    cardScroll(profile)
                        .id(profile.id)
                        .transition(cardTransition)
                } else {
                    emptyState
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .smooth(duration: 0.45), value: store.deck.first?.id)
        .animation(.smooth(duration: 0.3), value: store.deckState)
        .datingBar(edge: .bottom, barBackground: false) {
            ZStack {
                if store.deckState == .loaded, let profile = store.deck.first {
                    bottomControls(profile)
                        .transition(.opacity)
                }
            }
            .animation(.smooth(duration: 0.3), value: store.deckState == .loaded && !store.deck.isEmpty)
        }
        .onChange(of: store.deck.first?.id) { _, _ in model.deckTitle = nil }
        .onDisappear { model.deckTitle = nil }
        .sheet(item: $likeRequest, onDismiss: finishLike) { request in
            DatingLikeSheet(profile: request.profile, target: request.target) {
                sentLike = request
            }
        }
        .sheet(item: $reportContext) { context in
            ReportSheet(context: context) { _ in
                if let id = context.locationId, let profile = store.deck.first(where: { $0.id == id }) {
                    store.reported(profile)
                }
            }
        }
        .confirmationDialog(
            "Заблокировать анкету?",
            isPresented: Binding(get: { blockCandidate != nil }, set: { if !$0 { blockCandidate = nil } }),
            titleVisibility: .visible,
            presenting: blockCandidate
        ) { profile in
            Button("Заблокировать", role: .destructive) {
                Task { await store.block(profile) }
            }
        } message: { profile in
            Text("Вы и \(profile.firstName) больше не увидите друг друга в знакомствах. Разблокировать можно в настройках анкеты.")
        }
        .onChange(of: store.deck.first?.id) { _, current in
            if let request = likeRequest, request.profile.id != current, sentLike == nil {
                likeRequest = nil
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: store.likeTick)
        .sensoryFeedback(.impact(weight: .light), trigger: store.skipTick)
    }

    private var cardTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 28)),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private func cardScroll(_ profile: DatingProfile) -> some View {
        ScrollViewReader { proxy in
            cardScroll(profile, proxy: proxy)
        }
    }

    private func cardScroll(_ profile: DatingProfile, proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(spacing: DatingMetrics.blockSpacing) {
                if store.own?.status == .paused {
                    notice(
                        "pause.circle.fill",
                        "Ваша анкета на паузе",
                        "Вас сейчас не видят, но листать и ставить лайки можно."
                    )
                    .transition(.opacity)
                }
                if let quota = store.quota, quota.isExhausted {
                    notice(
                        "moon.zzz.fill",
                        "Лайки на сегодня всё",
                        "Новые в \(DatingFormat.resetTime(quota.resetsAt)). Листать можно и сейчас."
                    )
                    .transition(.opacity)
                }
                DatingProfileCard(
                    profile: profile,
                    sharedInterestIDs: Set(store.own?.content.interestIDs ?? []),
                    onLike: { target in requestLike(profile, target: target) },
                    likedTarget: sentLike?.profile.id == profile.id ? sentLike?.target : nil,
                    likesDimmed: store.quota?.isExhausted == true,
                    onOpenPhoto: { index in
                        photoRequest = DatingPhotoViewerRequest(photos: profile.photos, index: index)
                    },
                    photoNamespace: photoNamespace,
                    heroMenu: AnyView(profileMenu(profile))
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .animation(.smooth(duration: 0.3), value: store.own?.status == .paused)
            .animation(.smooth(duration: 0.3), value: store.quota?.isExhausted == true)
        }
        .scrollIndicators(.hidden)
        .datingBottomEdge()
        .onScrollGeometryChange(for: Bool.self) { geometry in
            let heroHeight = (geometry.containerSize.width - 32) / DatingMetrics.photoAspect
            return geometry.contentOffset.y + geometry.contentInsets.top > heroHeight * 0.8
        } action: { _, isHeroHidden in
            guard store.deck.first?.id == profile.id else { return }
            model.deckTitle = isHeroHidden ? DatingFormat.nameLine(profile) : nil
        }
        .datingPhotoViewer($photoRequest, in: photoNamespace, scrollProxy: proxy)
    }

    private func profileMenu(_ profile: DatingProfile) -> some View {
        Menu {
            Button("Пожаловаться", systemImage: "exclamationmark.bubble") {
                reportContext = ReportContext(
                    subject: "Жалоба на анкету знакомств",
                    locationType: "dating_profile",
                    locationId: profile.id,
                    metadata: [
                        "profile_user_id": .string(profile.id),
                        "first_name": .string(profile.firstName),
                        "screen": .string("dating_deck"),
                    ],
                    descriptionPlaceholder: "Что не так с этой анкетой?",
                    footerText: "Жалоба уйдёт модератору. Анкета пропадёт из вашей ленты.",
                    successMessage: "Спасибо, модератор проверит анкету."
                )
            }
            Button("Заблокировать", systemImage: "hand.raised", role: .destructive) {
                blockCandidate = profile
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
        }
        .datingGlassCircleButtonStyle()
        .accessibilityLabel("Ещё")
    }

    private func notice(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.datingAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.innerRadius))
        .accessibilityElement(children: .combine)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Анкеты закончились", systemImage: "checkmark.circle")
        } description: {
            Text(store.deckHasSkipped
                 ? "Новые появятся позже. Пока можно ещё раз посмотреть пропущенных."
                 : "Новые появятся позже.")
        } actions: {
            VStack(spacing: 10) {
                if store.deckHasSkipped {
                    Button("Показать пропущенных ещё раз") {
                        Task { await store.showSkippedAgain() }
                    }
                    .datingProminentButtonStyle()
                }
                Button("Изменить фильтры") { model.isFiltersPresented = true }
                    .datingGlassButtonStyle()
            }
            .controlSize(.large)
        }
    }

    private func bottomControls(_ profile: DatingProfile) -> some View {
        HStack(spacing: 12) {
            skipButton(profile)

            if store.undoCandidate != nil {
                Button {
                    store.undoSkip()
                } label: {
                    HStack(spacing: 8) {
                        DatingUndoCountdown()
                            .id(store.undoCandidate?.id)
                        Text("Вернуть")
                    }
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .frame(height: DatingMetrics.controlHeight)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .datingGlass(interactive: true, in: .capsule)
                .datingGlassID("undo", in: controlsNamespace)
                .accessibilityHint("Вернуть последнюю пропущенную анкету")
            }

            Spacer(minLength: 0)
        }
        .datingGlassGroup(spacing: 14)
        .animation(.bouncy(duration: 0.4), value: store.undoCandidate?.id)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private func skipButton(_ profile: DatingProfile) -> some View {
        let isLabeled = store.undoCandidate == nil
        return Button {
            guard likeRequest == nil else { return }
            store.skip(profile)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "xmark")
                    .font(.title3.weight(.bold))
                if isLabeled {
                    Text("Пропустить")
                        .font(.headline)
                        .fixedSize()
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.smooth(duration: 0.3).delay(0.12)),
                            removal: .opacity.animation(.easeOut(duration: 0.1))
                        ))
                }
            }
            .padding(.horizontal, isLabeled ? 22 : 0)
            .frame(minWidth: DatingMetrics.controlHeight, minHeight: DatingMetrics.controlHeight)
            .clipShape(.capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .datingGlass(interactive: true, in: .capsule)
        .datingGlassID("skip", in: controlsNamespace)
        .accessibilityLabel("Пропустить \(profile.firstName)")
    }

    private func requestLike(_ profile: DatingProfile, target: DatingLikeTarget) {
        guard store.deck.first?.id == profile.id else { return }
        if let quota = store.quota, quota.isExhausted {
            store.toast = ToastMessage(
                "Лайки на сегодня всё. Новые в \(DatingFormat.resetTime(quota.resetsAt))",
                systemImage: "moon.zzz.fill"
            )
            return
        }
        sentLike = nil
        likeRequest = LikeRequest(profile: profile, target: target)
    }

    private func finishLike() {
        guard let sentLike else { return }
        store.completeLike(sentLike.profile.id)
    }
}

private struct DatingUndoCountdown: View {
    @State private var remaining = 1.0

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 2)
            Circle()
                .trim(from: 0, to: remaining)
                .stroke(.secondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "arrow.uturn.backward")
                .font(.caption2.weight(.bold))
        }
        .frame(width: 22, height: 22)
        .onAppear {
            withAnimation(.linear(duration: DatingRules.undoWindow)) {
                remaining = 0
            }
        }
        .accessibilityHidden(true)
    }
}
