import SwiftUI
import PhotosUI

struct SuggestionView: View {
    @ObservedObject var viewModel: ProfileViewModel

    @AppStorage private var suggestionText: String
    @State private var submissionError: String?
    @State private var pickerSelection: [PhotosPickerItem] = []
    @StateObject private var attachments = SuggestionAttachments()
    @State private var waitTask: Task<Void, Never>?
    @FocusState private var isInputActive: Bool

    private let characterLimit = 4096
    private let draftKey: String

    init(viewModel: ProfileViewModel, draftKey: String) {
        self.viewModel = viewModel
        self.draftKey = draftKey
        _suggestionText = AppStorage(wrappedValue: "", draftKey)
    }

    private var isSending: Bool { viewModel.isSendingSuggestion }
    private var isWaitingForVideos: Bool { waitTask != nil && !isSending }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Ваша идея"), footer: Text("\(suggestionText.count)/\(characterLimit)")) {
                    ZStack(alignment: .topLeading) {
                        if suggestionText.isEmpty {
                            Text("Опишите ваше предложение...")
                                .foregroundColor(Color(UIColor.placeholderText))
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }

                        TextEditor(text: Binding(
                            get: { suggestionText },
                            set: { newValue in
                                if newValue.count <= characterLimit {
                                    suggestionText = newValue
                                }
                            }
                        ))
                        .frame(minHeight: 150)
                        .focused($isInputActive)
                    }
                }

                attachmentsSection

                Section {
                    Button(action: send) {
                        HStack(spacing: 10) {
                            if isSending {
                                ProgressView()
                                    .tint(.white)
                            } else if isWaitingForVideos {
                                ProgressView()
                                    .tint(.white)
                                Text(waitingTitle)
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                            } else {
                                Text("Отправить")
                                    .fontWeight(.bold)
                            }
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        suggestionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || waitTask != nil
                    )
                    .animation(.snappy, value: attachments.pendingVideoProgress)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            .disabled(isSending)
            .navigationTitle("Предложить улучшение")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture {
                isInputActive = false
            }
            .toolbar {
                DismissToolbarItem(.close, isDisabled: isSending) {
                    viewModel.isSuggestionSheetPresented = false
                }
            }
            .alert("Не удалось отправить предложение", isPresented: Binding(
                get: { submissionError != nil },
                set: { if !$0 { submissionError = nil } }
            )) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(submissionError ?? "")
            }
            .onChange(of: pickerSelection) { _, newItems in
                guard !newItems.isEmpty else { return }
                withAnimation(.snappy) {
                    attachments.add(newItems)
                }
                pickerSelection = []
            }
            .onDisappear {
                waitTask?.cancel()
                attachments.discardAll()
            }
        }
        .interactiveDismissDisabled(isSending)
    }

    private var attachmentsSection: some View {
        Section {
            if !attachments.items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(attachments.items) { item in
                            SuggestionAttachmentTile(
                                item: item,
                                onRemove: {
                                    withAnimation(.snappy) { attachments.remove(item.id) }
                                },
                                onRetry: { attachments.retry(item.id) }
                            )
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                        if attachments.canAddMore {
                            picker { addTile }
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.top, 2)
                }
                .scrollClipDisabled()
            } else {
                picker {
                    Label("Добавить фото или видео", systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }

            if let notice = attachments.notice {
                Label(notice, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        } header: {
            HStack {
                Text("Фото и видео")
                Spacer()
                Text("\(attachments.photoCount)/\(SuggestionAttachments.maxPhotos) фото · \(attachments.videoCount)/\(SuggestionAttachments.maxVideos) видео")
                    .monospacedDigit()
            }
        } footer: {
            Text("Покажите, как воспроизвести проблему: запись экрана часто объясняет лучше слов.")
        }
    }

    private func picker<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        PhotosPicker(
            selection: $pickerSelection,
            maxSelectionCount: attachments.pickerLimit,
            selectionBehavior: .ordered,
            matching: attachments.pickerFilter,
            preferredItemEncoding: .current,
            label: label
        )
        .buttonStyle(.borderless)
        .disabled(!attachments.canAddMore)
    }

    private var addTile: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.08))
            )
            .overlay {
                Image(systemName: "plus")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: SuggestionAttachmentTile.side, height: SuggestionAttachmentTile.side)
            .accessibilityLabel("Добавить фото или видео")
    }

    private var waitingTitle: String {
        let percent = Int(((attachments.pendingVideoProgress ?? 0) * 100).rounded())
        return "Загружаем видео · \(percent)%"
    }

    private func send() {
        isInputActive = false
        let text = suggestionText
        waitTask = Task {
            defer { waitTask = nil }
            do {
                let videoIDs = try await attachments.uploadedVideoIDs()
                try Task.checkCancellation()
                try await viewModel.sendSuggestion(
                    text,
                    images: attachments.photoData,
                    videoIDs: videoIDs,
                    draftKey: draftKey
                )
                attachments.markSent()
            } catch {
                guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
                submissionError = error.localizedDescription
            }
        }
    }
}

private struct SuggestionAttachmentTile: View {
    static let side: CGFloat = 84

    let item: SuggestionAttachments.Item
    let onRemove: () -> Void
    let onRetry: () -> Void

    var body: some View {
        content
            .frame(width: Self.side, height: Self.side)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(item.isVideo ? "Убрать видео" : "Убрать фото")
                .offset(x: 6, y: -6)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch item.content {
        case .loading:
            ZStack {
                Color(.systemGray5)
                ProgressView()
            }
        case let .photo(_, preview):
            Color(.systemGray5)
                .overlay {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Фото")
        case let .video(poster, durationMs, state):
            Color(.systemGray5)
                .overlay {
                    if let poster {
                        Image(uiImage: poster)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .overlay {
                    videoOverlay(state: state, durationMs: durationMs)
                }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Видео, \(ChatBubbleVideo.durationText(milliseconds: durationMs))")
            .accessibilityValue(accessibilityValue(for: state))
        }
    }

    @ViewBuilder
    private func videoOverlay(state: SuggestionAttachments.Item.VideoState, durationMs: Int) -> some View {
        switch state {
        case let .uploading(fraction):
            ZStack {
                Color.black.opacity(0.35)
                SuggestionUploadRing(fraction: fraction)
                    .frame(width: 34, height: 34)
            }
        case .ready:
            SuggestionDurationBadge(durationMs: durationMs)
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .transition(.opacity)
        case .failed:
            Button(action: onRetry) {
                ZStack {
                    Color.black.opacity(0.45)
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .font(.system(size: 30))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Повторить загрузку видео")
        }
    }

    private func accessibilityValue(for state: SuggestionAttachments.Item.VideoState) -> String {
        switch state {
        case let .uploading(fraction): "Загружается, \(Int(fraction * 100))%"
        case .ready: "Загружено"
        case let .failed(message): message
        }
    }
}

private struct SuggestionUploadRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.3), lineWidth: 3)
            Circle()
                .trim(from: 0, to: max(0.04, fraction))
                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: fraction)
        }
    }
}

struct SuggestionDurationBadge: View {
    let durationMs: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "play.fill")
                .font(.system(size: 8, weight: .bold))
            Text(ChatBubbleVideo.durationText(milliseconds: durationMs))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.black.opacity(0.55), in: Capsule())
    }
}
