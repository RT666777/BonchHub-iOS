import SwiftUI

struct DatingMatchView: View {
    let match: DatingMatch

    @State private var store = DatingStore.shared
    @State private var isOpeningChat = false
    @State private var showsDemoChatNotice = false
    @State private var appeared = false
    @State private var contentHeight: CGFloat = 360
    @EnvironmentObject private var messaging: UserMessagingStore
    @AppStorage("lastUserId") private var currentUserId = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    photos
                    VStack(spacing: 6) {
                        Text("Взаимно")
                            .font(.title2.bold())
                        Text("Вы и \(match.profile.firstName) лайкнули друг\u{00A0}друга. \(originLine).")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    if let comment = match.comment {
                        Text("«\(comment)»")
                            .font(.body)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity)
                            .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.innerRadius))
                    }
                }
                .padding(.horizontal, 4)
                buttons
            }
            .padding(.horizontal, 20)
            .padding(.top, 32)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
        .tint(.datingAccent)
        .sensoryFeedback(.success, trigger: appeared) { _, new in new }
        .task {
            appeared = true
            await sendFirstMessageIfNeeded()
        }
        .alert("Это демо-анкета", isPresented: $showsDemoChatNotice) {
            Button("Понятно", role: .cancel) { }
        } message: {
            Text("Написать пользователям из демонстрационных анкет нельзя.")
        }
    }

    private var photos: some View {
        HStack(spacing: 10) {
            photo(store.own?.content.photos.first)
            photo(match.profile.mainPhoto)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Вы и \(match.profile.firstName)")
    }

    private func photo(_ photo: DatingPhoto?) -> some View {
        Color.clear
            .frame(width: 76, height: 76)
            .overlay { DatingPhotoView(photo: photo) }
            .clipShape(.circle)
    }

    private var originLine: String {
        switch (match.startedByMe, match.target) {
        case let (true, .prompt(id)):
            return "Сначала вы лайкнули ответ «\(DatingCatalog.promptText(id))»"
        case (true, .photo):
            return "Сначала вы лайкнули фото"
        case let (false, .prompt(id)):
            return "Сначала лайкнули ваш ответ «\(DatingCatalog.promptText(id))»"
        case (false, .photo):
            return "Сначала лайкнули ваше фото"
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button {
                Task { await openChat() }
            } label: {
                HStack(spacing: 8) {
                    DatingButtonIcon(systemImage: "bubble.left.fill", isBusy: isOpeningChat)
                    Text("Написать")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .datingProminentButtonStyle()
            .allowsHitTesting(!isOpeningChat)

            Button {
                dismiss()
            } label: {
                Text("Позже")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 24)
            }
            .datingGlassButtonStyle()
        }
        .controlSize(.extraLarge)
    }

    private func sendFirstMessageIfNeeded() async {
        guard DatingBackendFactory.opensRealChats, match.startedByMe, let comment = match.comment else { return }
        await messaging.start(userId: currentUserId)
        guard let route = try? await messaging.openOrCreateDirectChat(peerUserId: match.peerUserID) else { return }
        await messaging.sendMessage(route: route, body: comment)
    }

    private func openChat() async {
        guard DatingBackendFactory.opensRealChats else {
            showsDemoChatNotice = true
            return
        }
        isOpeningChat = true
        defer { isOpeningChat = false }
        guard let route = await store.chatRoute(to: match.peerUserID, messaging: messaging, currentUserID: currentUserId) else {
            return
        }
        store.pendingChatRoute = route
        dismiss()
    }
}
