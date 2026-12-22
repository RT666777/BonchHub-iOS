import Combine
import SwiftUI
import UIKit

enum WallField: Hashable {
    case composer
    case editor(postID: Int)
}

@MainActor
final class WallScreenModel: ObservableObject {
    let feed: WallFeed
    let composer: WallComposer
    @Published private(set) var editor: WallComposer?
    let commentsPresentation = CommentThreadPresentationBridge.Handle()

    @Published var pendingDeletion: WallPost?
    @Published var report: ReportContext?
    @Published var failure: String?
    @Published var reportSucceeded = false

    private var subscriptions: Set<AnyCancellable> = []

    init(ownerUserID: String) {
        feed = WallFeed(ownerUserID: ownerUserID)
        composer = .composer(for: ownerUserID)
        feed.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &subscriptions)
    }

    func openComments(for post: WallPost, blockedUserIDs: Set<String>) {
        commentsPresentation.present(
            source: WallPostThreadSource(postID: post.id),
            blockedUserIDs: blockedUserIDs
        )
    }

    func beginEditing(_ post: WallPost) {
        guard editor?.editingPostID != post.id else { return }
        editor?.discard()
        editor = WallComposer(editing: post)
    }

    func cancelEditing() {
        editor?.discard()
        editor = nil
    }

    func saveEditing() {
        guard let editor else { return }
        Task {
            guard await editor.submit(to: feed), self.editor === editor else { return }
            withAnimation(.wallLayout) {
                self.editor = nil
            }
        }
    }

    func confirmDeletion() {
        guard let post = pendingDeletion else { return }
        pendingDeletion = nil
        if editor?.editingPostID == post.id {
            cancelEditing()
        }
        perform { try await self.feed.delete(postID: post.id) }
    }

    func togglePin(_ post: WallPost) {
        perform { try await self.feed.setPinned(postID: post.id, isPinned: !post.isPinned) }
        HapticManager.shared.impact(.light)
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
                failure = (error as? any UserFacingError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

extension View {
    func wallPresentations(_ model: WallScreenModel) -> some View {
        modifier(WallPresentationsModifier(model: model))
    }
}

private struct WallPresentationsModifier: ViewModifier {
    @ObservedObject var model: WallScreenModel

    func body(content: Content) -> some View {
        content
            .background(
                CommentThreadPresentationBridge(handle: model.commentsPresentation)
                    .frame(width: 0, height: 0)
            )
            .alert(
                "Удалить запись?",
                isPresented: Binding(
                    get: { model.pendingDeletion != nil },
                    set: { if !$0 { model.pendingDeletion = nil } }
                )
            ) {
                Button("Отмена", role: .cancel) {}
                Button("Удалить", role: .destructive) { model.confirmDeletion() }
            } message: {
                Text("Вместе с ней удалятся комментарии и реакции.")
            }
            .alert(
                "Не получилось",
                isPresented: Binding(
                    get: { model.failure != nil },
                    set: { if !$0 { model.failure = nil } }
                )
            ) {
                Button("Понятно", role: .cancel) {}
            } message: {
                Text(model.failure ?? "")
            }
            .sheet(item: $model.report) { context in
                ReportSheet(context: context) { _ in
                    model.reportSucceeded = true
                }
            }
            .alert("Жалоба отправлена", isPresented: $model.reportSucceeded) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Спасибо, запись будет проверена модерацией.")
            }
    }
}

extension View {
    func wallKeyboardHandling(_ focus: FocusState<WallField?>.Binding) -> some View {
        self
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .scrollDismissesKeyboard(.interactively)
            .dismissesKeyboardOnTap(focus)
    }

    func keepsWallFieldVisible(_ proxy: ScrollViewProxy, focus: FocusState<WallField?>.Binding) -> some View {
        modifier(WallFieldVisibility(proxy: proxy, focus: focus))
    }
}

private struct WallFieldVisibility: ViewModifier {
    let proxy: ScrollViewProxy
    var focus: FocusState<WallField?>.Binding

    func body(content: Content) -> some View {
        content
            .onChange(of: focus.wrappedValue) { _, field in
                guard field != nil else { return }
                revealField()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                revealField()
            }
    }

    private func revealField() {
        DispatchQueue.main.async {
            guard let field = focus.wrappedValue else { return }
            withAnimation(.wallLayout) {
                proxy.scrollTo(WallSections.bottomRowID(of: field))
            }
        }
    }
}
