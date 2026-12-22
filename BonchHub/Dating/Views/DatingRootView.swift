import SwiftUI

struct DatingEntryView: View {
    let firstName: String

    var body: some View {
        DatingRootView(firstName: firstName)
    }
}

nonisolated enum DatingSection: Hashable, Sendable {
    case deck
    case likes
}

@MainActor
@Observable
final class DatingRootModel {
    let pager = DatingPagerModel(pages: [DatingSection.deck, .likes])
    var deckTitle: String?
    var isWizardPresented = false
    var isFiltersPresented = false
    var isSettingsPresented = false
}

struct DatingRootView: View {
    let firstName: String

    @State private var store = DatingStore.shared
    @State private var model = DatingRootModel()
    @State private var avatarImage: UIImage?
    @AppStorage("lastUserId") private var userId = ""
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false
    @AppStorage("isUniversityAccountLinked") private var isUniversityAccountLinked = false
    @Namespace private var transitions
    @EnvironmentObject private var messaging: UserMessagingStore

    private var effectiveUserID: String {
        if isDemoMode, userId.isEmpty { return DemoModeStore.reviewUserId }
        return userId
    }

    private var section: DatingSection { model.pager.resting }

    var body: some View {
        @Bindable var model = model
        ZStack { content }
            .animation(.smooth(duration: 0.3), value: store.phase)
            .winterBackground()
            .navigationTitle(section == .deck ? model.deckTitle ?? "Знакомства" : "Знакомства")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .tint(.datingAccent)
            .hidesTabBarAlongsideTransition()
            .task(id: effectiveUserID) {
                await store.start(userID: effectiveUserID, viewer: viewer)
            }
            .task(id: store.own?.content.photos.first) {
                avatarImage = await DatingToolbarAvatar.image(for: store.own?.content.photos.first)
            }
            .onChange(of: section) { _, newValue in
                if newValue == .likes { store.markLikesSeen() }
            }
            .sheet(isPresented: $model.isWizardPresented, onDismiss: noteSavedDraft) {
                DatingWizardView()
                    .navigationTransition(.zoom(sourceID: "wizard", in: transitions))
            }
            .sheet(isPresented: $model.isFiltersPresented) {
                DatingFiltersSheet()
            }
            .navigationDestination(isPresented: $model.isSettingsPresented) {
                DatingSettingsView()
            }
            .sheet(item: $store.presentedMatch, onDismiss: openPendingChat) { match in
                DatingMatchView(match: match)
            }
            .toast($store.toast)
    }

    private func noteSavedDraft() {
        if store.phase == .ready {
            store.clearWizardDraft()
            return
        }
        guard store.phase == .needsProfile, store.wizardDraft != DatingProfileDraft() else { return }
        store.toast = ToastMessage("Черновик анкеты сохранён", systemImage: "tray.and.arrow.down.fill")
    }

    private func openPendingChat() {
        guard let route = store.pendingChatRoute else { return }
        store.pendingChatRoute = nil
        UserMessagingChatOverlayCoordinator.shared.presentChat(store: messaging, route: route)
    }

    private var viewer: DatingViewerContext {
        DatingViewerContext.current(firstName: firstName, isLinked: isUniversityAccountLinked || isDemoMode)
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle, .loading:
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
        case .signedOut:
            DatingWelcomeView(kind: .signIn, transitionNamespace: transitions) { }
                .transition(.opacity)
        case .needsProfile:
            DatingWelcomeView(kind: store.wizardDraft == DatingProfileDraft() ? .create : .resume,
                              transitionNamespace: transitions) {
                model.isWizardPresented = true
            }
            .transition(.opacity)
        case let .failed(message):
            ContentUnavailableView {
                Label("Не удалось открыть знакомства", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Повторить") { Task { await store.retry() } }
                    .datingProminentButtonStyle()
            }
            .transition(.opacity)
        case .ready:
            DatingSectionsView(model: model)
                .transition(.opacity)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if store.phase == .ready {
            if section == .deck {
                ToolbarItem(id: "filters", placement: .topBarTrailing) {
                    Button {
                        model.isFiltersPresented = true
                    } label: {
                        Image(systemName: store.filters.isDefault
                              ? "line.3.horizontal.decrease"
                              : "line.3.horizontal.decrease.circle.fill")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(store.filters.isDefault ? "Фильтры" : "Фильтры, включены")
                }
                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
            }
            ToolbarItem(id: "profile", placement: .topBarTrailing) {
                Button {
                    model.isSettingsPresented = true
                } label: {
                    Image(uiImage: avatarImage ?? DatingToolbarAvatar.placeholder)
                        .renderingMode(.original)
                }
                .accessibilityLabel("Моя анкета")
            }
        }
    }
}

private struct DatingSectionsView: View {
    let model: DatingRootModel

    var body: some View {
        DatingSectionPager(model: model.pager) { page in
            switch page {
            case .deck:
                DatingDeckView(model: model)
            case .likes:
                DatingLikesView(model: model)
            }
        }
        .datingBar(edge: .top) {
            DatingPagerPicker(title: "Раздел", model: model.pager) { page in
                switch page {
                case .deck: return "Анкеты"
                case .likes:
                    let count = DatingStore.shared.unseenLikesCount
                    return count > 0 ? "Лайки · \(count)" : "Лайки"
                }
            }
        }
    }
}

@MainActor
enum DatingToolbarAvatar {
    static let side: CGFloat = 32

    static let placeholder: UIImage = {
        let configuration = UIImage.SymbolConfiguration(pointSize: side * 0.9, weight: .regular)
            .applying(UIImage.SymbolConfiguration(hierarchicalColor: .secondaryLabel))
        return UIImage(systemName: "person.crop.circle.fill", withConfiguration: configuration) ?? UIImage()
    }()

    static func image(for photo: DatingPhoto?) async -> UIImage? {
        guard let photo else { return nil }
        let scale: CGFloat = 3
        let source: UIImage?
        if let art = DatingDemoArt(url: photo.url) {
            let renderer = ImageRenderer(content: art.frame(width: side, height: side))
            renderer.scale = scale
            source = renderer.uiImage
        } else {
            source = await ImageCacheService.shared.image(
                for: photo.url,
                filling: CGSize(width: side * scale, height: side * scale)
            )
        }
        guard let source, source.size.width > 0, source.size.height > 0 else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            let fill = max(side / source.size.width, side / source.size.height)
            let size = CGSize(width: source.size.width * fill, height: source.size.height * fill)
            source.draw(in: CGRect(
                x: (side - size.width) / 2,
                y: (side - size.height) / 2,
                width: size.width,
                height: size.height
            ))
        }
        return image.withRenderingMode(.alwaysOriginal)
    }
}

extension DatingViewerContext {
    static func current(firstName: String, isLinked: Bool) -> DatingViewerContext {
        let info = AcademicInfoStore.shared.info
        var academic: DatingAcademic?
        if let info {
            let faculty = info.isVisible(.faculty) ? info.values[.faculty] : nil
            let course = info.isVisible(.course) ? info.values[.course].flatMap { Int($0) } : nil
            let value = DatingAcademic(faculty: faculty, course: course)
            academic = value.isEmpty ? nil : value
        }
        let name = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        return DatingViewerContext(
            firstName: name.isEmpty ? "Без имени" : name,
            academic: academic,
            groupID: info?.values[.group],
            isVerifiedStudent: isLinked
        )
    }
}
