import Combine
import SwiftUI

struct PeopleListsRequest: Identifiable, Equatable {
    let kind: SocialListKind
    var id: SocialListKind { kind }
}

@MainActor
@Observable
final class PeopleListsModel {
    let userId: String
    let pager: FriendsPager<SocialListKind>
    let friends: SocialPeopleList
    let followers: SocialPeopleList
    let following: SocialPeopleList
    private(set) var busy: Set<String> = []
    var errorMessage: String?

    @ObservationIgnored private var cancellable: AnyCancellable?

    init(userId: String, initial: SocialListKind) {
        self.userId = userId
        pager = FriendsPager(pages: SocialListKind.allCases, initial: initial)
        func list(_ kind: SocialListKind) -> SocialPeopleList {
            SocialPeopleList { offset, limit in
                try await SocialService.shared.list(kind, userId: userId, offset: offset, limit: limit)
            }
        }
        friends = list(.friends)
        followers = list(.followers)
        following = list(.following)
    }

    func list(_ kind: SocialListKind) -> SocialPeopleList {
        switch kind {
        case .friends: return friends
        case .followers: return followers
        case .following: return following
        }
    }

    func start() {
        guard cancellable == nil else { return }
        friends.reload()
        followers.reload()
        following.reload()
        cancellable = SocialStore.shared.changes.sink { [weak self] peer in
            guard let self, peer.map({ !self.busy.contains($0) }) ?? true else { return }
            [self.friends, self.followers, self.following].forEach { $0.reload() }
        }
    }

    func perform(_ action: SocialAction, on person: SocialPerson) {
        guard !busy.contains(person.id) else { return }
        let lists = [friends, followers, following]
        let previous = person.relation
        if let previous {
            let optimistic: SocialRelation
            switch action {
            case .follow: optimistic = SocialRelation(following: true, followedBy: previous.followedBy)
            case .unfollow: optimistic = SocialRelation(following: false, followedBy: previous.followedBy)
            case .dismissRequest, .removeFollower: optimistic = previous
            }
            lists.forEach { $0.update(person.id, relation: optimistic) }
        }
        busy.insert(person.id)
        HapticManager.shared.impact(.light)
        Task {
            defer { busy.remove(person.id) }
            do {
                let relation = try await SocialStore.shared.perform(action, userId: person.id)
                lists.forEach { $0.update(person.id, relation: relation) }
            } catch {
                if let previous { lists.forEach { $0.update(person.id, relation: previous) } }
                guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
                HapticManager.shared.notification(.error)
                errorMessage = FriendsScreenModel.presentable(error)
            }
        }
    }
}

struct PeopleListsSheet: View {
    let name: String
    let counts: SocialProfileSummary.Counts?
    let onOpenProfile: (String) -> Void

    @State private var model: PeopleListsModel
    @Environment(\.dismiss) private var dismiss

    init(
        userId: String,
        name: String,
        counts: SocialProfileSummary.Counts?,
        initial: SocialListKind,
        onOpenProfile: @escaping (String) -> Void
    ) {
        self.name = name
        self.counts = counts
        self.onOpenProfile = onOpenProfile
        _model = State(initialValue: PeopleListsModel(userId: userId, initial: initial))
    }

    var body: some View {
        NavigationStack {
            FriendsPagerView(pager: model.pager) { kind in
                PeopleListPage(model: model, kind: kind, open: open)
            }
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                PeopleListsPicker(model: model.pager, label: label)
            }
            .winterBackground()
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Закрыть")
                }
            }
        }
        .presentationDragIndicator(.visible)
        .onAppear { model.start() }
        .alert("Не получилось", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private func label(_ kind: SocialListKind) -> String {
        let title: String
        let count: Int?
        switch kind {
        case .friends: (title, count) = ("Друзья", counts?.friends)
        case .followers: (title, count) = ("Подписчики", counts?.followers)
        case .following: (title, count) = ("Подписки", counts?.following)
        }
        guard let count else { return title }
        return "\(title) \(FeedFormat.count(count))"
    }

    private func open(_ userId: String) {
        dismiss()
        onOpenProfile(userId)
    }
}

private struct PeopleListsPicker: View {
    let model: FriendsPager<SocialListKind>
    let label: (SocialListKind) -> String

    var body: some View {
        FriendsSegmentedControl(
            titles: model.pages.map(label),
            selected: model.pages.firstIndex(of: model.heading) ?? 0,
            resting: model.resting,
            onSelect: { model.select(model.pages[$0]) }
        )
        .frame(height: FriendsSegmentedControl.height)
        .sensoryFeedback(.selection, trigger: model.heading)
    }
}

private struct PeopleListPage: View {
    let model: PeopleListsModel
    let kind: SocialListKind
    let open: (String) -> Void

    var body: some View {
        let list = model.list(kind)
        List {
            if list.people.isEmpty {
                placeholder(list)
            } else if kind == .friends {
                let mutual = list.people.filter { $0.relation?.isFriend == true && !$0.isSelf }
                let others = list.people.filter { !($0.relation?.isFriend == true && !$0.isSelf) }
                if !mutual.isEmpty {
                    Section {
                        ForEach(mutual) { row($0, in: list) }
                    } header: {
                        Text("Общие · \(mutual.count)")
                    }
                }
                if !others.isEmpty {
                    Section {
                        ForEach(others) { row($0, in: list) }
                    } header: {
                        if !mutual.isEmpty { Text("Остальные") }
                    }
                }
            } else {
                Section {
                    ForEach(list.people) { row($0, in: list) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8 + FriendsSegmentedControl.height, for: .scrollContent)
        .drivesNavigationBar(model.pager.heading == kind)
    }

    private func row(_ person: SocialPerson, in list: SocialPeopleList) -> some View {
        SocialPersonRow(
            person: person,
            subtitle: person.isSelf ? "это вы" : person.defaultSubtitle,
            onOpen: { if !person.isSelf { open(person.id) } }
        ) {
            SocialRelationButton(person: person, isBusy: model.busy.contains(person.id)) { action in
                model.perform(action, on: person)
            }
        }
        .onAppear { list.loadMoreIfNeeded(after: person) }
    }

    @ViewBuilder
    private func placeholder(_ list: SocialPeopleList) -> some View {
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
                ContentUnavailableView(emptyTitle, systemImage: "person.2")
            }
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var emptyTitle: String {
        switch kind {
        case .friends: return "Друзей пока нет"
        case .followers: return "Подписчиков нет"
        case .following: return "Подписок нет"
        }
    }
}
