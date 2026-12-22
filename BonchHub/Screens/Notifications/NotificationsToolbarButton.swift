import SwiftUI

struct NotificationsToolbarButton: View {
    let action: () -> Void

    @ObservedObject private var store = NotificationFeedStore.shared
    @EnvironmentObject private var announcements: AnnouncementsStore

    init(action: @escaping () -> Void) {
        self.action = action
    }

    private var unreadCount: Int {
        store.unreadCount + announcements.unread.count
    }

    private var hasUnread: Bool { unreadCount > 0 }

    var body: some View {
        Button(action: action) {
            Image(systemName: hasUnread ? "bell.badge" : "bell")
                .symbolRenderingMode(hasUnread ? .palette : .monochrome)
                .foregroundStyle(hasUnread ? Color.red : Color.primary, Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.25), value: hasUnread)
        }
        .accessibilityLabel("Уведомления")
        .accessibilityValue(unreadCount > 0 ? "\(unreadCount) непрочитанных" : "Все прочитаны")
    }
}
