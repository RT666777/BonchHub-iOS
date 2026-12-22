import SwiftUI

struct FeedMutedAuthorsView: View {
    let store: FeedStore

    @Environment(\.dismiss) private var dismiss
    @State private var authors: [FeedAuthor]?
    @State private var errorMessage: String?
    @State private var restoring: Set<String> = []

    var body: some View {
        List {
            if let authors {
                Section {
                    ForEach(authors) { author in
                        row(author)
                    }
                } footer: {
                    if !authors.isEmpty {
                        Text("Записи скрытых авторов не показываются ни в одном разделе ленты. Подписка и переписка остаются.")
                    }
                }
            }
        }
        .overlay {
            if let errorMessage, authors == nil {
                ContentUnavailableView {
                    Label("Не загрузилось", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Повторить") { Task { await load() } }
                }
            } else if authors == nil {
                ProgressView()
            } else if authors?.isEmpty == true {
                ContentUnavailableView(
                    "Никого не скрыто",
                    systemImage: "person.crop.circle.badge.checkmark",
                    description: Text("Скрыть автора можно в меню его записи.")
                )
            }
        }
        .navigationTitle("Скрытые авторы")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            DismissToolbarItem(.close) { dismiss() }
        }
        .task { await load() }
    }

    private func row(_ author: FeedAuthor) -> some View {
        HStack(spacing: 12) {
            AvatarView(url: author.avatarURL, name: author.name, size: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(author.name)
                    .lineLimit(1)
                if let username = author.username {
                    Text("@\(username)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .listRowSeparatorStartsHere()
            Spacer(minLength: 8)
            Button("Вернуть") {
                Task { await restore(author) }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .disabled(restoring.contains(author.id))
        }
    }

    private func load() async {
        errorMessage = nil
        do {
            authors = try await store.mutedAuthors()
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func restore(_ author: FeedAuthor) async {
        restoring.insert(author.id)
        defer { restoring.remove(author.id) }
        do {
            try await store.unmute(author)
            withAnimation(.smooth) { authors?.removeAll { $0.id == author.id } }
        } catch {
            guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
            errorMessage = error.localizedDescription
        }
    }
}
