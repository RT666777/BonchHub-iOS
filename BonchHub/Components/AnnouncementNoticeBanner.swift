import SwiftUI
import UIKit

struct AnnouncementNoticeBanner: View {
    struct Accent: Equatable {
        var symbol: String
        var color: Color = .accentColor
        var tintOpacity: Double
        var counter: String?
    }

    let title: String
    let text: String
    var compact: Bool = false
    var accent: Accent?
    let onDismiss: () -> Void
    let onActivate: () -> Void

    init(announcement: Announcement, compact: Bool = false,
         onDismiss: @escaping () -> Void, onActivate: @escaping () -> Void) {
        self.init(title: announcement.title, text: announcement.description, compact: compact,
                  accent: nil, onDismiss: onDismiss, onActivate: onActivate)
    }

    init(title: String, text: String, compact: Bool = false, accent: Accent?,
         onDismiss: @escaping () -> Void, onActivate: @escaping () -> Void) {
        self.title = title
        self.text = text
        self.compact = compact
        self.accent = accent
        self.onDismiss = onDismiss
        self.onActivate = onActivate
    }

    private var titleFontSize: CGFloat { compact ? 13 : 15 }
    private var textFontSize: CGFloat { compact ? 12 : 15 }
    private var topPadding: CGFloat { compact ? 10 : 9 }
    private var bottomPadding: CGFloat { compact ? 10 : 9 }
    private var leadingPadding: CGFloat {
        if accent != nil { return compact ? 12 : 12 }
        return compact ? 28 : 16
    }
    private var trailingPadding: CGFloat { compact ? 20 : 16 }
    private var titleLineLimit: Int { compact ? 1 : 2 }
    private var textLineLimit: Int { compact ? 1 : 3 }
    private var closeButtonSize: CGFloat { compact ? 22 : 28 }

    var body: some View {
        VStack(spacing: 0) {
            content

            if compact {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 1.0 / UIScreen.main.scale)
            }
        }
        .background {
            ZStack {
                Color(.systemBackground)
                if let accent {
                    accent.color.opacity(accent.tintOpacity)
                }
            }
        }
    }

    private var content: some View {
        HStack(alignment: .center, spacing: compact ? 6 : 8) {
            if let accent {
                Image(systemName: accent.symbol)
                    .font(.system(size: compact ? 15 : 17, weight: .semibold))
                    .foregroundStyle(accent.color)
                    .frame(width: compact ? 22 : 26)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: compact ? 1 : 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(.system(size: titleFontSize, weight: .semibold))
                        .foregroundColor(Color(.label))
                        .lineLimit(titleLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                    if let counter = accent?.counter {
                        Spacer(minLength: 4)
                        Text(counter)
                            .font(.system(size: compact ? 11 : 12, weight: .medium))
                            .foregroundColor(Color(.secondaryLabel))
                            .monospacedDigit()
                            .layoutPriority(1)
                    }
                }
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: textFontSize, weight: .regular))
                        .foregroundColor(Color(.secondaryLabel))
                        .lineLimit(textLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                onActivate()
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: compact ? 11 : 13, weight: .semibold))
                    .foregroundColor(Color(.secondaryLabel))
                    .frame(width: closeButtonSize, height: closeButtonSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Скрыть уведомление")
        }
        .padding(.leading, leadingPadding)
        .padding(.trailing, trailingPadding)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
    }
}

struct AnnouncementBannerHost: View {
    @ObservedObject var store: AnnouncementsStore
    var compact: Bool = false
    var onOpenGroupPost: (GroupPost) -> Void
    @Environment(\.openDeepLink) private var openDeepLink
    @State private var presentedDetail: Announcement?
    @State private var pendingDeepLink: DeepLink?

    private var groupBoard: GroupBoardStore { GroupBoardStore.shared }

    private var slot: GroupBannerQueue.Slot<Announcement>? {
        GroupBannerQueue.head(local: store.localCurrent, group: groupBoard.bannerAnnouncements, app: store.appCurrent)
    }

    var body: some View {
        Group {
            switch slot {
            case let .local(announcement), let .app(announcement):
                AnnouncementNoticeBanner(
                    announcement: announcement,
                    compact: compact,
                    onDismiss: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            store.dismissAll()
                        }
                    },
                    onActivate: {
                        activate(announcement)
                    }
                )
                .transition(.asymmetric(
                    insertion: .move(edge: .top).combined(with: .opacity),
                    removal: .opacity.combined(with: .move(edge: .top))
                ))
                .id("app-\(announcement.id)")
            case let .group(post, position, total):
                AnnouncementNoticeBanner(
                    title: post.title,
                    text: post.bannerPreview,
                    compact: compact,
                    accent: .init(
                        symbol: post.isImportant ? "exclamationmark.circle.fill" : "megaphone.fill",
                        color: post.isImportant ? .orange : .accentColor,
                        tintOpacity: post.isImportant ? 0.14 : 0.07,
                        counter: total > 1 ? "\(position) из \(total)" : nil
                    ),
                    onDismiss: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            groupBoard.markRead([post.id])
                        }
                    },
                    onActivate: {
                        onOpenGroupPost(post)
                        withAnimation(.easeInOut(duration: 0.25)) {
                            groupBoard.markRead([post.id])
                        }
                    }
                )
                .transition(.asymmetric(
                    insertion: .move(edge: .top).combined(with: .opacity),
                    removal: .opacity.combined(with: .move(edge: .top))
                ))
                .id("group-\(post.id)")
            case nil:
                EmptyView()
            }
        }
        .sheet(item: $presentedDetail, onDismiss: routePendingDeepLink) { announcement in
            AnnouncementDetailView(
                announcement: announcement,
                onFollowLink: {
                    followFromSheet(announcement)
                },
                onFollowInApp: { link in
                    pendingDeepLink = link
                    presentedDetail = nil
                },
                onConfirm: {
                    presentedDetail = nil
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.dismissAll()
                    }
                }
            )
        }
    }

    private func activate(_ announcement: Announcement) {
        let detailed = AnnouncementRichText(markup: announcement.detailed_description)
        if !detailed.isEmpty {
            presentedDetail = announcement
            return
        }
        guard let target = announcement.linkTarget else { return }
        route(target)
    }

    private func followFromSheet(_ announcement: Announcement) {
        switch announcement.linkTarget {
        case let .inApp(link):
            pendingDeepLink = link
            presentedDetail = nil
        case let .external(url):
            UIApplication.shared.open(url)
            presentedDetail = nil
        case nil:
            presentedDetail = nil
        }
    }

    private func routePendingDeepLink() {
        guard let link = pendingDeepLink else { return }
        pendingDeepLink = nil
        openDeepLink(link)
    }

    private func route(_ target: Announcement.LinkTarget) {
        switch target {
        case let .inApp(link):
            openDeepLink(link)
        case let .external(url):
            UIApplication.shared.open(url)
        }
    }
}

private struct AnnouncementDetailView: View {
    let announcement: Announcement
    let onFollowLink: () -> Void
    let onFollowInApp: (DeepLink) -> Void
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(announcement.title)
                        .font(.title2.bold())
                    Text(announcement.description)
                        .font(.body)
                        .foregroundColor(.secondary)
                    let detailed = AnnouncementRichText(markup: announcement.detailed_description)
                    if !detailed.isEmpty {
                        Divider().padding(.vertical, 4)
                        AnnouncementRichTextView(content: detailed, onInAppLink: onFollowInApp)
                    }
                    switch announcement.linkTarget {
                    case let .inApp(link):
                        Button {
                            onFollowLink()
                        } label: {
                            Label("Перейти", systemImage: "arrow.forward.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.top, 4)
                        .accessibilityHint(Text(link.urlString))
                    case let .external(url):
                        Link(destination: url) {
                            HStack(spacing: 6) {
                                Image(systemName: "link")
                                Text(url.host ?? url.absoluteString)
                                    .lineLimit(1)
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                        .padding(.top, 4)
                    case nil:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("Уведомление")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DoneToolbarItem {
                    onConfirm()
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
