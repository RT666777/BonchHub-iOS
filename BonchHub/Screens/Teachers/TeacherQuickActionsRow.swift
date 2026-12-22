import SwiftUI

struct TeacherQuickActionsRow: View {
    let teacher: TeacherProfile

    @EnvironmentObject private var chatsStore: TeacherChatsStore
    @Environment(\.openDeepLink) private var openDeepLink
    @Environment(\.teacherChatReturn) private var chatReturn
    @AppStorage("lastUserId") private var userId = ""
    @AppStorage("isUniversityAccountLinked") private var isUniversityAccountLinked = false
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false

    @State private var isShowingFiles = false
    @State private var isShowingLinkAlert = false
    @State private var composeRequest: ComposeRequest?
    @State private var sentNotice: String?
    @State private var isResolvingRoute = false
    @State private var anchor = PresentationAnchor.Handle()

    private struct ComposeRequest: Identifiable {
        let id = UUID()
        let recipient: TeacherMessageRecipient?
    }

    private var isLKAvailable: Bool {
        isUniversityAccountLinked || isDemoMode
    }

    private var route: TeacherMessagingRoute {
        chatsStore.messagingRoute(teacherID: teacher.id, fullName: teacher.fullName)
    }

    var body: some View {
        GlassActionsRow(
            items: [
                GlassActionItem(
                    title: "Написать",
                    systemImage: "message.fill",
                    style: .prominent,
                    feedback: .tap,
                    isBusy: isResolvingRoute,
                    isEnabled: !isLKAvailable || route.isAvailable,
                    action: openMessages
                ),
                GlassActionItem(
                    title: "Файлы",
                    systemImage: "folder.fill",
                    feedback: .tap,
                    action: openFiles
                )
            ],
            shape: .capsule
        )
        .background(
            PresentationAnchor(handle: anchor)
                .frame(width: 0, height: 0)
        )
        .navigationDestination(isPresented: $isShowingFiles) {
            UIKitNavigationScreen {
                GroupFilesViewController(senderFilter: GroupFileSenderFilter(name: teacher.fullName))
            }
            .ignoresSafeArea()
        }
        .sheet(item: $composeRequest) { request in
            TeacherMessageComposerView(userId: userId, lockedRecipient: request.recipient) { _ in
                openThreadAfterCompose()
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .alert("Нужен личный кабинет", isPresented: $isShowingLinkAlert) {
            Button("Привязать") {
                openDeepLink(DeepLink(destination: .tabRoot(.profile), highlight: .universityAccount))
            }
            Button("Не сейчас", role: .cancel) {}
        } message: {
            Text("Переписка с преподавателями и файлы группы работают на данных личного кабинета университета. Привяжите его в профиле.")
        }
        .alert(
            "Сообщение отправлено",
            isPresented: Binding(get: { sentNotice != nil }, set: { if !$0 { sentNotice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sentNotice ?? "")
        }
    }

    private func openFiles() {
        guard isLKAvailable else {
            isShowingLinkAlert = true
            return
        }
        isShowingFiles = true
    }

    private func openMessages() {
        guard isLKAvailable else {
            isShowingLinkAlert = true
            return
        }
        guard !isResolvingRoute else { return }

        switch route {
        case .thread(let id):
            presentThread(id: id)
        case .compose(let recipient):
            composeRequest = ComposeRequest(recipient: recipient)
        case .unavailable:
            break
        case .unknown:
            isResolvingRoute = true
            Task {
                await chatsStore.load(userId: userId)
                isResolvingRoute = false
                switch route {
                case .thread(let id): presentThread(id: id)
                case .compose(let recipient): composeRequest = ComposeRequest(recipient: recipient)
                case .unknown: composeRequest = ComposeRequest(recipient: nil)
                case .unavailable: break
                }
            }
        }
    }

    private func presentThread(id: String) {
        if let chatReturn, chatReturn.threadID == id {
            chatReturn.perform()
            return
        }
        guard let source = anchor.sourceController else { return }
        TeacherChatPresentation.present(threadID: id, store: chatsStore, userId: userId, from: source)
    }

    private func openThreadAfterCompose() {
        let teacherName = teacher.shortName ?? teacher.fullName
        Task {
            await chatsStore.refreshAfterCompose(userId: userId)
            if case .thread(let id) = route {
                presentThread(id: id)
            } else {
                sentNotice = "Преподаватель \(teacherName) получит его в личном кабинете."
            }
        }
    }
}
