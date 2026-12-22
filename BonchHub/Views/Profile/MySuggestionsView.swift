import SwiftUI
import Combine

struct MySuggestionsView: View {
    @ObservedObject private var store = MySuggestionsStore.shared

    var body: some View {
        Group {
            if store.suggestions.isEmpty {
                emptyOrLoading
            } else {
                list
            }
        }
        .navigationTitle("Мои предложения")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.revalidateIfNeeded() }
        .refreshable { await store.reload() }
    }

    @ViewBuilder
    private var emptyOrLoading: some View {
        if store.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.errorMessage {
            ContentUnavailableView {
                Label("Не удалось загрузить", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Повторить") { Task { await store.reload() } }
            }
        } else {
            ContentUnavailableView(
                "Пока пусто",
                systemImage: "lightbulb",
                description: Text("Здесь появятся ваши предложения и их статус.")
            )
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(store.suggestions) { suggestion in
                    NavigationLink {
                        SuggestionDetailView(suggestion: suggestion)
                    } label: {
                        MySuggestionCard(suggestion: suggestion)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 16)
        }
        .winterBackground()
    }
}

private struct MySuggestionCard: View {
    let suggestion: Suggestion

    private var status: SuggestionStatus { suggestion.kind ?? .new }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Text(suggestion.text)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            SuggestionProgressBar(suggestion: suggestion)

            HStack {
                SuggestionStatusBadge(status: status, size: .small)
                Spacer()
                Text(SuggestionDate.display(suggestion.created_at))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}

struct SuggestionDetailView: View {
    let suggestion: Suggestion
    @State private var galleryConfig: GalleryConfig?

    private var status: SuggestionStatus { suggestion.kind ?? .new }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                progressCard
                ideaCard
                if suggestion.attachmentCount > 0 { imagesSection }
                timelineCard
            }
            .padding(16)
        }
        .winterBackground()
        .navigationTitle(String("Обращение №\(suggestion.id)"))
        .navigationBarTitleDisplayMode(.inline)
        .suggestionGallery($galleryConfig)
    }

    private var progressCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: status.systemImage)
                    .font(.title3)
                    .foregroundStyle(status.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Текущий этап")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(status.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                Spacer()
            }

            SuggestionProgressBar(suggestion: suggestion)
                .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
    }

    private var ideaCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ваша идея")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(suggestion.text)
                .font(.body)
                .foregroundStyle(.primary)
            Text("Отправлено \(SuggestionDate.display(suggestion.created_at))")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
    }

    private var imagesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Вложения")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(suggestion.videos) { video in
                        SuggestionVideoButton(video: video, side: 110)
                    }
                    ForEach(Array(suggestion.images.enumerated()), id: \.offset) { index, path in
                        SecureImageView(imagePath: path, contentMode: .fill, owned: true)
                            .frame(width: 110, height: 110)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onTapGesture {
                                galleryConfig = GalleryConfig(
                                    images: suggestion.images,
                                    initialIndex: index,
                                    owned: true
                                )
                            }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
    }

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("История")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 12)

            let events = suggestion.events
            if events.isEmpty {
                Text("Пока без изменений.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                    SuggestionTimelineRow(
                        event: event,
                        isFirst: index == 0,
                        isLast: index == events.count - 1
                    )
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
    }
}

struct SuggestionTimelineRow: View {
    let event: SuggestionEvent
    let isFirst: Bool
    let isLast: Bool

    private var kind: SuggestionStatus? { event.kind }
    private var tint: Color { kind?.tint ?? .secondary }
    private var title: String { kind?.title ?? event.status }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : Color(.systemGray4))
                    .frame(width: 2, height: 10)
                ZStack {
                    Circle().fill(tint.opacity(0.15)).frame(width: 26, height: 26)
                    Image(systemName: kind?.systemImage ?? "circle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(tint)
                }
                Rectangle()
                    .fill(isLast ? Color.clear : Color(.systemGray4))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 26)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(SuggestionDate.display(event.created_at))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let actor = event.actor_name {
                    Text(actor)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let comment = event.comment, !comment.isEmpty {
                    Text(comment)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(.tertiarySystemGroupedBackground))
                        )
                }
            }
            .padding(.bottom, isLast ? 0 : 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
