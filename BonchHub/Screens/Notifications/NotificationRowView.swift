import SwiftUI

struct NotificationRowView: View {
    let row: NotificationRow

    private var isRead: Bool {
        !row.isUnread && row.chatUnreadCount == nil
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            leading

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.title)
                        .font(.subheadline.weight(isRead ? .regular : .semibold))
                        .foregroundStyle(isRead ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                        .lineLimit(1)

                    if let repeats = row.repeatCount {
                        Text("×\(repeats)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(.tertiarySystemFill), in: .capsule)
                    }

                    Spacer(minLength: 0)

                    Text(row.date, format: .dateTime.hour().minute())
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }

                if !row.body.isEmpty {
                    Text(row.body)
                        .font(.subheadline)
                        .foregroundStyle(isRead ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .listRowSeparatorStartsHere()

            trailingMark
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var leading: some View {
        if let peer = row.peer {
            AvatarView(url: peer.avatarURL, name: peer.displayName, size: 38)
        } else {
            Image(systemName: row.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isRead ? AnyShapeStyle(row.tint.opacity(0.75)) : AnyShapeStyle(.white))
                .frame(width: 38, height: 38)
                .background {
                    if isRead {
                        Circle().fill(Color(.tertiarySystemFill))
                    } else {
                        Circle().fill(row.tint.gradient)
                    }
                }
        }
    }

    @ViewBuilder
    private var trailingMark: some View {
        if let badge = row.chatUnreadCount {
            Text("\(badge)")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor, in: .capsule)
                .padding(.top, 2)
        } else if row.isUnread {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
        }
    }

    private var accessibilityLabel: Text {
        let state: Text
        if row.isUnread {
            state = Text("Не прочитано. ")
        } else if isRead {
            state = Text("Прочитано. ")
        } else {
            state = Text("")
        }
        return state + Text(row.title) + Text(". ") + Text(row.body)
    }
}

struct NotificationAnnouncementDetail: View {
    let announcement: Announcement
    let onFollow: (DeepLink) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(announcement.title)
                        .font(.title2.bold())
                    Text(announcement.description)
                        .font(.body)
                        .foregroundStyle(.secondary)

                    let detailed = AnnouncementRichText(markup: announcement.detailed_description)
                    if !detailed.isEmpty {
                        Divider().padding(.vertical, 4)
                        AnnouncementRichTextView(content: detailed, onInAppLink: onFollow)
                    }

                    switch announcement.linkTarget {
                    case let .inApp(link):
                        Button {
                            onFollow(link)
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
            .navigationTitle("Оповещение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.close) { dismiss() }
            }
        }
    }
}
