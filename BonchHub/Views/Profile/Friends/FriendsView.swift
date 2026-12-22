import SwiftUI
import UIKit

struct FriendsView: View {
    @State private var model: FriendsScreenModel
    @AppStorage("lastUserId") private var myId = ""
    @State private var searchDisplayMode: SearchFieldPlacement.NavigationBarDrawerDisplayMode = .always

    init(initialSection: FriendsScreenModel.Section) {
        let myId = UserDefaults.standard.string(forKey: "lastUserId") ?? ""
        _model = State(initialValue: FriendsScreenModel(myId: myId, initial: initialSection))
    }

    var body: some View {
        @Bindable var model = model
        FriendsPagerView(pager: model.pager) { section in
            FriendsSectionPage(model: model, section: section)
        }
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
        .overlay(alignment: .top) {
            FriendsSectionPicker(model: model)
        }
        .winterBackground()
        .navigationTitle("Друзья")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $model.query,
            placement: .navigationBarDrawer(displayMode: searchDisplayMode),
            prompt: "Поиск по имени"
        )
        .searchPresentationToolbarBehavior(.avoidHidingContent)
        .opensUserProfiles(of: myId)
        .onAppear { model.start() }
        .onNavigationTransitionEnd { searchDisplayMode = .automatic }
        .onChange(of: model.pager.resting) { _, section in
            model.sectionShown(section)
        }
        .confirmationDialog(
            confirmationTitle,
            isPresented: Binding(
                get: { model.confirmation != nil },
                set: { if !$0 { model.confirmation = nil } }
            ),
            titleVisibility: .visible,
            presenting: model.confirmation
        ) { confirmation in
            switch confirmation {
            case let .removeFriend(person):
                Button("Удалить из друзей", role: .destructive) {
                    model.perform(.unfollow, on: person, in: .friends)
                }
            case let .removeFollower(person):
                Button("Убрать из подписчиков", role: .destructive) {
                    model.perform(.removeFollower, on: person, in: .followers)
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: { confirmation in
            switch confirmation {
            case let .removeFriend(person):
                Text("\(person.firstName) останется в ваших подписчиках.")
            case let .removeFollower(person):
                Text("\(person.firstName) больше не будет подписан(а) на вас.")
            }
        }
        .alert("Не получилось", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var confirmationTitle: String {
        switch model.confirmation {
        case let .removeFriend(person)?: return "Удалить \(person.name) из друзей?"
        case let .removeFollower(person)?: return "Убрать \(person.name) из подписчиков?"
        case nil: return ""
        }
    }
}

private struct FriendsSectionPicker: View {
    let model: FriendsScreenModel
    @ObservedObject private var social = SocialStore.shared

    var body: some View {
        FriendsSegmentedControl(
            titles: FriendsScreenModel.Section.allCases.map(title),
            selected: FriendsScreenModel.Section.allCases.firstIndex(of: model.pager.heading) ?? 0,
            resting: model.pager.resting,
            onSelect: { model.pager.select(FriendsScreenModel.Section.allCases[$0]) }
        )
        .frame(height: FriendsSegmentedControl.height)
        .sensoryFeedback(.selection, trigger: model.pager.heading)
    }

    private func title(_ section: FriendsScreenModel.Section) -> String {
        switch section {
        case .friends: return "Друзья"
        case .requests:
            let incoming = social.incomingRequests
            return incoming > 0 ? "Заявки \(FeedFormat.count(incoming))" : "Заявки"
        case .followers: return "Подписчики"
        case .following: return "Подписки"
        }
    }
}

struct FriendsSegmentedControl: UIViewRepresentable {
    static let height: CGFloat = 44

    let titles: [String]
    let selected: Int
    let resting: AnyHashable
    let onSelect: (Int) -> Void

    func makeUIView(context: Context) -> ContainerView {
        ContainerView()
    }

    func updateUIView(_ view: ContainerView, context: Context) {
        view.onSelect = onSelect
        view.update(titles: titles, selected: selected)
        DispatchQueue.main.async { view.attachScrollView() }
    }

    final class ContainerView: UIView {
        var onSelect: (Int) -> Void = { _ in }
        private let control = UISegmentedControl()
        private var edgeInteraction: AnyObject?

        override init(frame: CGRect) {
            super.init(frame: frame)
            control.translatesAutoresizingMaskIntoConstraints = false
            control.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.onSelect(self.control.selectedSegmentIndex)
            }, for: .valueChanged)
            addSubview(control)
            NSLayoutConstraint.activate([
                control.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
                control.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
                control.topAnchor.constraint(equalTo: topAnchor, constant: 4),
                control.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            ])
            if #available(iOS 26.0, *) {
                let interaction = UIScrollEdgeElementContainerInteraction()
                interaction.edge = .top
                addInteraction(interaction)
                edgeInteraction = interaction
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func update(titles: [String], selected: Int) {
            if control.numberOfSegments != titles.count {
                control.removeAllSegments()
                for (index, title) in titles.enumerated() {
                    control.insertSegment(withTitle: title, at: index, animated: false)
                }
            } else {
                for (index, title) in titles.enumerated() where control.titleForSegment(at: index) != title {
                    control.setTitle(title, forSegmentAt: index)
                }
            }
            if control.selectedSegmentIndex != selected {
                control.selectedSegmentIndex = selected
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachScrollView()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            attachScrollView()
        }

        private weak var trackedScrollView: UIScrollView?
        private var offsetObservation: NSKeyValueObservation?

        func attachScrollView() {
            guard let scrollView = owningController?.contentScrollView(for: .top),
                  scrollView !== trackedScrollView else { return }
            trackedScrollView = scrollView
            offsetObservation = scrollView.observe(\.contentOffset, options: [.initial, .new]) { [weak self] scrollView, _ in
                MainActor.assumeIsolated { self?.updateEdge(for: scrollView) }
            }
        }

        private func updateEdge(for scrollView: UIScrollView) {
            guard #available(iOS 26.0, *),
                  let interaction = edgeInteraction as? UIScrollEdgeElementContainerInteraction else { return }
            let isScrolled = scrollView.contentOffset.y > -scrollView.adjustedContentInset.top + 0.5
            let target = isScrolled ? scrollView : nil
            if interaction.scrollView !== target {
                interaction.scrollView = target
            }
        }

        private var owningController: UIViewController? {
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let controller = next as? UIViewController, controller.parent is UINavigationController {
                    return controller
                }
                responder = next
            }
            return nil
        }
    }
}

private struct FriendsSectionPage: View {
    let model: FriendsScreenModel
    let section: FriendsScreenModel.Section

    var body: some View {
        Group {
            switch section {
            case .friends:
                FriendsListPage(model: model)
            case .requests:
                RequestsListPage(model: model)
            case .followers:
                FollowersListPage(model: model)
            case .following:
                FollowingListPage(model: model)
            }
        }
        .drivesNavigationBar(model.pager.heading == section)
    }
}

private struct FriendsPageActions {
    let openProfile: (String) -> Void
    let findPeople: () -> Void
}

private struct FriendsPageList: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listStyle(.insetGrouped)
            .contentMargins(.top, 8 + FriendsSegmentedControl.height, for: .scrollContent)
            .scrollDismissesKeyboard(.immediately)
    }
}

private extension View {
    func friendsPageList() -> some View {
        modifier(FriendsPageList())
    }
}

private struct FriendsPlaceholder: View {
    let list: SocialPeopleList
    let emptyTitle: String
    let emptySystemImage: String
    var emptyDescription: String? = nil
    var showsFindPeople = true
    let isSearching: Bool
    let onFindPeople: () -> Void

    var body: some View {
        Group {
            switch list.phase {
            case .idle, .loading:
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 24)
            case let .failed(message):
                ContentUnavailableView {
                    Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Повторить") { list.reload() }
                }
            case .loaded:
                if isSearching {
                    ContentUnavailableView.search
                } else {
                    ContentUnavailableView {
                        Label(emptyTitle, systemImage: emptySystemImage)
                    } description: {
                        if let emptyDescription { Text(emptyDescription) }
                    } actions: {
                        if showsFindPeople {
                            Button("Найти людей", action: onFindPeople)
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

private struct FriendsPageEnvironment<Content: View>: View {
    @Environment(\.openUserProfile) private var openUserProfile
    @Environment(\.openDeepLink) private var openDeepLink
    @ViewBuilder let content: (FriendsPageActions) -> Content

    var body: some View {
        content(FriendsPageActions(
            openProfile: { openUserProfile?(userID: $0) },
            findPeople: { openDeepLink(DeepLink(destination: .menu(.publicUsers))) }
        ))
    }
}

private struct FriendsListPage: View {
    let model: FriendsScreenModel
    @ObservedObject private var presence = PresenceStore.shared
    @EnvironmentObject private var messaging: UserMessagingStore
    @AppStorage("lastUserId") private var myId = ""
    @State private var watched: Set<String> = []
    @State private var openingChat: String?

    var body: some View {
        FriendsPageEnvironment { actions in
            let people = model.visible(model.friends)
            let online = people.filter { presence.presence(for: $0.userId)?.online == true }
            let offline = people.filter { presence.presence(for: $0.userId)?.online != true }
            List {
                if people.isEmpty {
                    FriendsPlaceholder(
                        list: model.friends,
                        emptyTitle: "Друзей пока нет",
                        emptySystemImage: "person.2",
                        emptyDescription: "Друзья — те, с кем вы подписаны друг на друга.",
                        isSearching: !model.trimmedQuery.isEmpty,
                        onFindPeople: actions.findPeople
                    )
                } else {
                    if !online.isEmpty {
                        Section {
                            ForEach(online) { row($0, actions: actions) }
                        } header: {
                            Text("В сети · \(online.count)")
                        }
                    }
                    if !offline.isEmpty {
                        if online.isEmpty {
                            Section {
                                ForEach(offline) { row($0, actions: actions) }
                            }
                        } else {
                            Section {
                                ForEach(offline) { row($0, actions: actions) }
                            } header: {
                                Text("Остальные")
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .friendsPageList()
        }
        .onAppear { watch(model.friends.people.map(\.id)) }
        .onChange(of: model.friends.people.map(\.id)) { _, ids in watch(ids) }
        .onDisappear { watch([]) }
    }

    private func row(_ person: SocialPerson, actions: FriendsPageActions) -> some View {
        SocialPersonRow(
            person: person,
            subtitle: subtitle(person),
            isCompactTrailing: true,
            onOpen: { actions.openProfile(person.id) }
        ) {
            SocialRowButton(
                title: "",
                systemImage: "message.fill",
                kind: .tinted,
                isBusy: openingChat == person.id,
                accessibilityTitle: "Написать"
            ) {
                openChat(with: person)
            }
        }
        .contextMenu {
            Button {
                openChat(with: person)
            } label: {
                Label("Написать", systemImage: "message")
            }
            Button(role: .destructive) {
                model.confirmation = .removeFriend(person)
            } label: {
                Label("Удалить из друзей", systemImage: "person.badge.minus")
            }
        }
        .onAppear { model.friends.loadMoreIfNeeded(after: person) }
    }

    private func subtitle(_ person: SocialPerson) -> String? {
        if let group = person.group, !group.isEmpty { return group }
        let presence = presence.presence(for: person.userId)
        if presence?.online == true { return "в сети" }
        if let text = PresenceFormatter.statusText(for: presence) { return "был(а) \(text)" }
        return person.defaultSubtitle
    }

    private func watch(_ ids: [String]) {
        let next = Set(ids)
        let store = PresenceStore.shared
        store.retain(contentsOf: next.subtracting(watched))
        store.release(contentsOf: watched.subtracting(next))
        watched = next
    }

    private func openChat(with person: SocialPerson) {
        guard openingChat == nil else { return }
        openingChat = person.id
        Task {
            defer { openingChat = nil }
            do {
                await messaging.start(userId: myId)
                let route = try await messaging.openOrCreateDirectChat(peerUserId: person.id)
                UserMessagingChatOverlayCoordinator.shared.presentChat(store: messaging, route: route)
            } catch where !error.isCancellation {
                HapticManager.shared.notification(.error)
                model.errorMessage = error.localizedDescription
            } catch {}
        }
    }
}

private struct RequestsListPage: View {
    let model: FriendsScreenModel

    var body: some View {
        FriendsPageEnvironment { actions in
            let incoming = model.visible(model.incoming)
            let outgoing = model.visible(model.outgoing)
            List {
                if incoming.isEmpty && outgoing.isEmpty {
                    FriendsPlaceholder(
                        list: model.incoming.isLoaded ? model.outgoing : model.incoming,
                        emptyTitle: "Заявок нет",
                        emptySystemImage: "person.badge.plus",
                        isSearching: !model.trimmedQuery.isEmpty,
                        onFindPeople: actions.findPeople
                    )
                }
                if !incoming.isEmpty {
                    Section {
                        ForEach(incoming) { incomingRow($0, actions: actions) }
                    } header: {
                        Text("Новые")
                    }
                }
                if !outgoing.isEmpty {
                    Section {
                        ForEach(outgoing) { outgoingRow($0, actions: actions) }
                    } header: {
                        Text("Отправленные")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .friendsPageList()
        }
    }

    private func incomingRow(_ person: SocialPerson, actions: FriendsPageActions) -> some View {
        SocialPersonRow(
            person: person,
            subtitle: incomingSubtitle(person),
            isNew: person.isNew,
            onOpen: { actions.openProfile(person.id) },
            trailing: { EmptyView() },
            below: {
                Group {
                    switch model.outcomes[person.id] {
                    case .accepted?:
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark")
                            Text("Друзья")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                    case .keptAsFollower?:
                        Text("В подписчиках")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    case nil:
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { answerButtons(person) }
                            VStack(alignment: .leading, spacing: 8) { answerButtons(person) }
                        }
                    }
                }
                .frame(minHeight: 30)
                .padding(.top, 6)
                .transition(.opacity)
            }
        )
        .contextMenu {
            if model.outcomes[person.id] == nil {
                Button {
                    model.perform(.follow, on: person, in: .requests)
                } label: {
                    Label("Принять", systemImage: "person.badge.plus")
                }
                Button {
                    model.perform(.dismissRequest, on: person, in: .requests)
                } label: {
                    Label("Оставить в подписчиках", systemImage: "person")
                }
            }
        }
        .onAppear { model.incoming.loadMoreIfNeeded(after: person) }
    }

    @ViewBuilder
    private func answerButtons(_ person: SocialPerson) -> some View {
        SocialRowButton(title: "Принять", kind: .filled, isBusy: model.isBusy(person)) {
            model.perform(.follow, on: person, in: .requests)
        }
        SocialRowButton(title: "Оставить", kind: .gray) {
            model.perform(.dismissRequest, on: person, in: .requests)
        }
        .disabled(model.isBusy(person))
    }

    private func outgoingRow(_ person: SocialPerson, actions: FriendsPageActions) -> some View {
        SocialPersonRow(
            person: person,
            subtitle: person.since.map { Self.relative($0) } ?? person.defaultSubtitle,
            onOpen: { actions.openProfile(person.id) }
        ) {
            SocialRowButton(title: "Отозвать", kind: .gray, isBusy: model.isBusy(person)) {
                model.perform(.unfollow, on: person, in: .requests)
            }
        }
        .contextMenu {
            Button(role: .destructive) {
                model.perform(.unfollow, on: person, in: .requests)
            } label: {
                Label("Отозвать заявку", systemImage: "xmark")
            }
        }
        .onAppear { model.outgoing.loadMoreIfNeeded(after: person) }
    }

    private func incomingSubtitle(_ person: SocialPerson) -> String? {
        var parts: [String] = []
        if let subtitle = person.defaultSubtitle { parts.append(subtitle) }
        if let mutual = person.mutualFriends, mutual > 0 {
            parts.append("\(mutual) \(FeedFormat.plural(mutual, "общий друг", "общих друга", "общих друзей"))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func relative(_ date: Date) -> String {
        if Date().timeIntervalSince(date) < 60 { return "только что" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.unitsStyle = .full
        return formatter
    }()
}

private struct FollowersListPage: View {
    let model: FriendsScreenModel

    var body: some View {
        FriendsPageEnvironment { actions in
            let people = model.visible(model.followers)
            List {
                if people.isEmpty {
                    FriendsPlaceholder(
                        list: model.followers,
                        emptyTitle: "Подписчиков нет",
                        emptySystemImage: "person.3",
                        emptyDescription: "Здесь будут те, кто подписан на вас, но не у вас в друзьях.",
                        showsFindPeople: false,
                        isSearching: !model.trimmedQuery.isEmpty,
                        onFindPeople: actions.findPeople
                    )
                } else {
                    Section {
                        ForEach(people) { row($0, actions: actions) }
                    } header: {
                        Text("Подписаны на вас")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .friendsPageList()
        }
    }

    private func row(_ person: SocialPerson, actions: FriendsPageActions) -> some View {
        SocialPersonRow(
            person: person,
            subtitle: person.relation?.requestDismissed == true ? "оставили в подписчиках" : person.defaultSubtitle,
            isCompactTrailing: true,
            onOpen: { actions.openProfile(person.id) }
        ) {
            HStack(spacing: 4) {
                SocialRowButton(
                    title: "",
                    systemImage: "person.fill.badge.plus",
                    kind: .tinted,
                    isBusy: model.isBusy(person),
                    accessibilityTitle: "В друзья"
                ) {
                    model.perform(.follow, on: person, in: .followers)
                }
                Menu {
                    menuItems(person)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Ещё")
            }
        }
        .contextMenu { menuItems(person) }
        .onAppear { model.followers.loadMoreIfNeeded(after: person) }
    }

    @ViewBuilder
    private func menuItems(_ person: SocialPerson) -> some View {
        Button {
            model.perform(.follow, on: person, in: .followers)
        } label: {
            Label("Добавить в друзья", systemImage: "person.badge.plus")
        }
        Button(role: .destructive) {
            model.confirmation = .removeFollower(person)
        } label: {
            Label("Убрать из подписчиков", systemImage: "person.badge.minus")
        }
    }
}

private struct FollowingListPage: View {
    let model: FriendsScreenModel

    var body: some View {
        FriendsPageEnvironment { actions in
            let people = model.visible(model.following)
            List {
                if people.isEmpty {
                    FriendsPlaceholder(
                        list: model.following,
                        emptyTitle: "Подписок нет",
                        emptySystemImage: "person.crop.circle.badge.plus",
                        emptyDescription: "Здесь будут те, на кого вы подписаны, но кто не у вас в друзьях.",
                        isSearching: !model.trimmedQuery.isEmpty,
                        onFindPeople: actions.findPeople
                    )
                } else {
                    Section {
                        ForEach(people) { row($0, actions: actions) }
                    } header: {
                        Text("Вы подписаны")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .friendsPageList()
        }
    }

    private func row(_ person: SocialPerson, actions: FriendsPageActions) -> some View {
        SocialPersonRow(
            person: person,
            subtitle: subtitle(person),
            onOpen: { actions.openProfile(person.id) }
        ) {
            SocialRowButton(title: "Отписаться", kind: .gray, isBusy: model.isBusy(person)) {
                model.perform(.unfollow, on: person, in: .following)
            }
        }
        .contextMenu {
            Button(role: .destructive) {
                model.perform(.unfollow, on: person, in: .following)
            } label: {
                Label("Отписаться", systemImage: "person.badge.minus")
            }
        }
        .onAppear { model.following.loadMoreIfNeeded(after: person) }
    }

    private func subtitle(_ person: SocialPerson) -> String? {
        if let relation = person.relation, relation.following, !relation.followedBy {
            return "ждёт ответа"
        }
        return person.defaultSubtitle
    }
}

