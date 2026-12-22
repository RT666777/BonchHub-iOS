import SwiftUI

struct NotificationsView: View {
    @ObservedObject private var store = NotificationFeedStore.shared
    @EnvironmentObject private var announcements: AnnouncementsStore
    @EnvironmentObject private var messaging: UserMessagingStore

    @AppStorage("lastUserId") private var userId = ""
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false

    @Environment(\.openDeepLink) private var openDeepLink

    @State private var filter: NotificationCategory?
    @State private var presentedAnnouncement: Announcement?
    @State private var showClearConfirmation = false
    @State private var pendingDeepLink: DeepLink?

    private var canAccessMessages: Bool {
        AppTab.isMessagesAvailable(isDemoMode: isDemoMode, userId: userId)
    }

    private var allRows: [NotificationRow] {
        NotificationCenterFeed.rows(
            events: store.items,
            announcements: announcements.unread,
            readAnnouncements: announcements.read,
            chats: messaging.chats,
            includeChats: canAccessMessages
        )
    }

    private var visibleRows: [NotificationRow] {
        guard let filter else { return allRows }
        return allRows.filter { $0.category == filter }
    }

    private var days: [NotificationDay] {
        NotificationCenterFeed.days(from: visibleRows)
    }

    private var availableCategories: [NotificationCategory] {
        let present = Set(allRows.map(\.category))
        return NotificationCategory.allCases.filter { present.contains($0) }
    }

    private var hasUnread: Bool {
        store.unreadCount > 0 || !announcements.unread.isEmpty
    }

    private var canClear: Bool {
        !store.items.isEmpty || !announcements.read.isEmpty
    }

    var body: some View {
        List {
            ForEach(days) { day in
                Section {
                    ForEach(day.rows) { row in
                        NotificationRowView(row: row)
                            .contentShape(Rectangle())
                            .onTapGesture { activate(row) }
                            .swipeActions(edge: .trailing) { trailingActions(for: row) }
                            .swipeActions(edge: .leading) { leadingActions(for: row) }
                            .task { await loadMoreIfNeeded(after: row) }
                    }
                } header: {
                    Text(day.title)
                }
            }

            if store.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowSeparator(.hidden)
            }
        }
        .winterListBackground()
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Уведомления")
        .navigationBarTitleDisplayMode(.inline)
        .topFilterBar {
            if availableCategories.count > 1 {
                NotificationFilterBar(
                    categories: availableCategories,
                    selection: $filter,
                    unreadByCategory: unreadByCategory
                )
            }
        }
        .overlay {
            if days.isEmpty {
                emptyState
            }
        }
        .toolbar { toolbarMenu }
        .refreshable {
            await store.reload()
            announcements.loadIfNeeded(force: true)
        }
        .task {
            await store.revalidateIfNeeded()
            announcements.loadIfNeeded()
        }
        .onChange(of: availableCategories) { _, categories in
            if let filter, !categories.contains(filter) { self.filter = nil }
        }
        .sheet(item: $presentedAnnouncement, onDismiss: routePendingDeepLink) { announcement in
            NotificationAnnouncementDetail(
                announcement: announcement,
                onFollow: { link in
                    pendingDeepLink = link
                    presentedAnnouncement = nil
                }
            )
        }
        .confirmationDialog(
            "Очистить уведомления?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Очистить", role: .destructive) {
                store.clear()
                announcements.clearReadHistory()
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Список опустеет на всех ваших устройствах. Сами оценки, файлы и сообщения останутся на месте.")
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if store.isLoading && store.items.isEmpty {
            ProgressView()
        } else if filter != nil {
            ContentUnavailableView(
                "Здесь пусто",
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text("В этой категории пока нет уведомлений.")
            )
        } else if let error = store.errorMessage, store.items.isEmpty {
            ContentUnavailableView {
                Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("Повторить") { Task { await store.reload() } }
            }
        } else {
            ContentUnavailableView(
                "Уведомлений нет",
                systemImage: "bell.slash",
                description: Text("Здесь появятся изменения в расписании, оценки, файлы группы и всё остальное, о чём мы вам сообщаем.")
            )
        }
    }

    @ToolbarContentBuilder
    private var toolbarMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    markAllRead()
                } label: {
                    Label("Прочитать все", systemImage: "checkmark.circle")
                }
                .disabled(!hasUnread)

                Button(role: .destructive) {
                    showClearConfirmation = true
                } label: {
                    Label("Очистить", systemImage: "trash")
                }
                .disabled(!canClear)

                Divider()

                Button {
                    openDeepLink(DeepLink(destination: .profile(.notifications)))
                } label: {
                    Label("Настройки уведомлений", systemImage: "gearshape")
                }
            } label: {
                Label("Ещё", systemImage: "ellipsis")
            }
        }
    }

    @ViewBuilder
    private func trailingActions(for row: NotificationRow) -> some View {
        switch row.source {
        case let .event(event):
            Button(role: .destructive) {
                store.dismiss(event)
            } label: {
                Label("Удалить", systemImage: "trash")
            }
        case let .announcement(announcement) where !row.isUnread:
            Button(role: .destructive) {
                announcements.forget(announcement)
            } label: {
                Label("Удалить", systemImage: "trash")
            }
        case .announcement, .chat:
            EmptyView()
        }
    }

    @ViewBuilder
    private func leadingActions(for row: NotificationRow) -> some View {
        if row.isUnread {
            Button {
                markRead(row)
            } label: {
                Label("Прочитать", systemImage: "envelope.open")
            }
            .tint(.blue)
        }
    }

    private func activate(_ row: NotificationRow) {
        markRead(row)

        if case let .announcement(announcement) = row.source {
            let detailed = AnnouncementRichText(markup: announcement.detailed_description)
            if !detailed.isEmpty {
                presentedAnnouncement = announcement
                return
            }
            if case let .external(url) = announcement.linkTarget {
                UIApplication.shared.open(url)
                return
            }
        }

        guard let link = row.deepLink else { return }
        openDeepLink(link)
    }

    private func markRead(_ row: NotificationRow) {
        switch row.source {
        case let .event(event):
            store.markRead(event)
        case let .announcement(announcement):
            announcements.markRead(announcement)
        case .chat:
            break
        }
    }

    private func markAllRead() {
        store.markAllRead()
        announcements.dismissAll()
    }

    private func loadMoreIfNeeded(after row: NotificationRow) async {
        guard filter == nil, case let .event(event) = row.source else { return }
        await store.loadMoreIfNeeded(currentItem: event)
    }

    private func routePendingDeepLink() {
        guard let link = pendingDeepLink else { return }
        pendingDeepLink = nil
        openDeepLink(link)
    }

    private var unreadByCategory: [NotificationCategory: Int] {
        allRows.reduce(into: [:]) { counts, row in
            guard row.isUnread else { return }
            counts[row.category, default: 0] += 1
        }
    }
}
