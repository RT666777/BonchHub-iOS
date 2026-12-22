import SwiftUI
import Combine

struct GroupCandidate: Identifiable, Hashable {
    let userId: String
    let name: String
    let avatarURL: String?
    let subtitle: String?

    var id: String { userId }

    var shortName: String {
        name.split(separator: " ").first.map(String.init) ?? name
    }

    init(userId: String, name: String, avatarURL: String?, subtitle: String?) {
        self.userId = userId
        self.name = name
        self.avatarURL = avatarURL?.nilIfBlankForGroups
        self.subtitle = subtitle?.nilIfBlankForGroups
    }

    init(profile: PublicUserResponse) {
        self.init(
            userId: profile.userId,
            name: profile.displayName,
            avatarURL: profile.avatar_url,
            subtitle: profile.username.map(Username.display) ?? profile.status
        )
    }

    init(person: SocialPerson) {
        self.init(
            userId: person.userId,
            name: person.name,
            avatarURL: person.avatarUrl,
            subtitle: person.username.map(Username.display)
        )
    }

    init(peer: UserChatPeer) {
        self.init(userId: peer.userId, name: peer.displayName, avatarURL: peer.avatarURL, subtitle: peer.status)
    }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        if name.range(of: needle, options: .caseInsensitive) != nil { return true }
        let username = Username.normalized(needle)
        guard !username.isEmpty, let subtitle, subtitle.hasPrefix("@") else { return false }
        return subtitle.range(of: username, options: .caseInsensitive) != nil
    }
}

@MainActor
final class GroupMemberPickerModel: ObservableObject {
    @Published var query = "" {
        didSet { scheduleSearch() }
    }
    @Published private(set) var selected: [GroupCandidate] = []
    @Published private(set) var friends: [GroupCandidate] = []
    @Published private(set) var recents: [GroupCandidate] = []
    @Published private(set) var searchResults: [GroupCandidate] = []
    @Published private(set) var isLoadingInitial = false
    @Published private(set) var isSearching = false
    @Published private(set) var searchError: String?

    let existingMemberIds: Set<String>
    private let currentUserId: String?
    private let profileService = ProfileService()
    private var searchTask: Task<Void, Never>?
    private var hasLoaded = false

    init(store: UserMessagingStore, existingMemberIds: Set<String> = []) {
        self.existingMemberIds = existingMemberIds
        let currentUserId = APIClient.shared.authenticatedUserId
        self.currentUserId = currentUserId
        recents = store.chats
            .filter { !$0.isGroup }
            .map { store.resolvedPeer(for: $0) }
            .filter { !$0.isGroupPlaceholder && $0.userId != currentUserId && !store.isUserBlocked($0.userId) }
            .map(GroupCandidate.init(peer:))
    }

    var selectedIds: Set<String> { Set(selected.map(\.userId)) }

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    func isSelected(_ candidate: GroupCandidate) -> Bool {
        selected.contains { $0.userId == candidate.userId }
    }

    func toggle(_ candidate: GroupCandidate) {
        guard !existingMemberIds.contains(candidate.userId) else { return }
        if let index = selected.firstIndex(where: { $0.userId == candidate.userId }) {
            selected.remove(at: index)
        } else {
            selected.append(candidate)
        }
    }

    func deselect(userIds: [String]) {
        let ids = Set(userIds)
        selected.removeAll { ids.contains($0.userId) }
    }

    func name(of userId: String) -> String? {
        selected.first { $0.userId == userId }?.name
    }

    func loadIfNeeded() async {
        guard !hasLoaded, let currentUserId else { return }
        hasLoaded = true
        isLoadingInitial = true
        defer { isLoadingInitial = false }
        do {
            let people = try await SocialService.shared.friends(userId: currentUserId)
            friends = people
                .filter { $0.userId != currentUserId }
                .map(GroupCandidate.init(person:))
        } catch {
            hasLoaded = !error.isCancellation
        }
    }

    var suggestedSections: [(title: String, people: [GroupCandidate])] {
        let friendIds = Set(friends.map(\.userId))
        let otherRecents = recents.filter { !friendIds.contains($0.userId) }
        var sections: [(String, [GroupCandidate])] = []
        if !friends.isEmpty { sections.append(("Друзья", friends)) }
        if !otherRecents.isEmpty { sections.append(("Недавние чаты", otherRecents)) }
        return sections
    }

    var searchSections: [(title: String, people: [GroupCandidate])] {
        let query = trimmedQuery
        var seen = Set<String>()
        let local = (friends + recents).filter { $0.matches(query) && seen.insert($0.userId).inserted }
        let global = searchResults.filter { seen.insert($0.userId).inserted }
        var sections: [(String, [GroupCandidate])] = []
        if !local.isEmpty { sections.append(("Друзья и чаты", local)) }
        if !global.isEmpty { sections.append(("Публичные профили", global)) }
        return sections
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = trimmedQuery
        guard !query.isEmpty else {
            searchResults = []
            searchError = nil
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.search(query)
        }
    }

    private func search(_ query: String) async {
        do {
            let response = try await profileService.fetchPublicUsers(page: 1, pageSize: 30, query: query)
            guard !Task.isCancelled, query == trimmedQuery else { return }
            searchResults = response.items
                .map { $0.trimmingWhitespace() }
                .filter { $0.userId != currentUserId }
                .map(GroupCandidate.init(profile:))
            searchError = nil
        } catch where !error.isCancellation {
            guard query == trimmedQuery else { return }
            searchResults = []
            searchError = GroupChatErrorText.make(for: error, operation: .refresh).message
        } catch {
            return
        }
        isSearching = false
    }
}

struct GroupMemberPickerList: View {
    @ObservedObject var model: GroupMemberPickerModel
    var isDisabled = false

    @State private var listBottom: CGFloat = 0
    @State private var keyboardTop: CGFloat?

    private var keyboardOverlap: CGFloat {
        guard let keyboardTop else { return 0 }
        return max(listBottom - keyboardTop, 0)
    }

    var body: some View {
        List {
            if model.trimmedQuery.isEmpty {
                suggestedContent
            } else {
                searchContent
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, keyboardOverlap, for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { listBottom = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let screenHeight = (note.object as? UIScreen)?.bounds.height ?? UIScreen.main.bounds.height
            keyboardTop = frame.minY < screenHeight ? frame.minY : nil
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardTop = nil
        }
        .topFilterBar {
            GroupSelectedChipsBar(people: model.selected) { model.toggle($0) }
        }
        .searchable(
            text: $model.query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Поиск по имени или @имени"
        )
        .searchPresentationToolbarBehavior(.avoidHidingContent)
        .disabled(isDisabled)
        .task { await model.loadIfNeeded() }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    @ViewBuilder
    private var suggestedContent: some View {
        let sections = model.suggestedSections
        if sections.isEmpty {
            if model.isLoadingInitial {
                loadingRow
            } else {
                Section {
                    ContentUnavailableView(
                        "Найдите людей",
                        systemImage: "person.2",
                        description: Text("Наберите имя или @имя — здесь появятся публичные профили.")
                    )
                }
            }
        } else {
            ForEach(sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.people) { row($0) }
                }
            }
        }
    }

    @ViewBuilder
    private var searchContent: some View {
        let sections = model.searchSections
        ForEach(sections, id: \.title) { section in
            Section(section.title) {
                ForEach(section.people) { row($0) }
            }
        }
        if model.isSearching {
            loadingRow
        } else if let error = model.searchError {
            Section {
                ContentUnavailableView(
                    "Поиск не удался",
                    systemImage: "wifi.exclamationmark",
                    description: Text(error)
                )
            }
        } else if sections.isEmpty {
            Section {
                ContentUnavailableView.search(text: model.trimmedQuery)
            }
        }
    }

    private var loadingRow: some View {
        Section {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 12)
        }
    }

    private func row(_ candidate: GroupCandidate) -> some View {
        let isMember = model.existingMemberIds.contains(candidate.userId)
        let isSelected = isMember || model.isSelected(candidate)
        return Button {
            model.toggle(candidate)
        } label: {
            GroupPersonRow(
                name: candidate.name,
                avatarURL: candidate.avatarURL,
                subtitle: isMember ? "Уже в группе" : candidate.subtitle
            ) {
                GroupSelectionMark(isSelected: isSelected)
                    .opacity(isMember ? 0.4 : 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isMember)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct GroupSelectionMark: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Image(systemName: "circle")
                .foregroundStyle(.tertiary)
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.tint)
                .scaleEffect(isSelected ? 1 : 0.4)
                .opacity(isSelected ? 1 : 0)
        }
        .font(.title2)
        .animation(.snappy(duration: 0.22), value: isSelected)
    }
}

struct GroupPersonRow<Accessory: View>: View {
    let name: String
    let avatarURL: String?
    var subtitle: String?
    var subtitleStyle: AnyShapeStyle = AnyShapeStyle(.secondary)
    @ViewBuilder var accessory: () -> Accessory

    static var avatarSize: CGFloat { 40 }
    static var avatarSpacing: CGFloat { 12 }

    var body: some View {
        WholePointHeight {
            content
        }
        .contentShape(Rectangle())
    }

    private var content: some View {
        HStack(spacing: Self.avatarSpacing) {
            AvatarView(url: avatarURL, name: name, size: Self.avatarSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(subtitleStyle)
                        .lineLimit(1)
                }
            }
            .listRowSeparatorStartsHere()
            Spacer(minLength: 8)
            accessory()
        }
    }
}

struct WholePointHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let size = subview.sizeThatFits(proposal)
        return CGSize(width: size.width, height: size.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: bounds.width, height: nil)
        )
    }
}

extension String {
    fileprivate var nilIfBlankForGroups: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
