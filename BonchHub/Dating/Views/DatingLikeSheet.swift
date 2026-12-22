import SwiftUI

struct DatingLikeSheet: View {
    let profile: DatingProfile
    let target: DatingLikeTarget
    let onSent: () -> Void

    @State private var store = DatingStore.shared
    @State private var comment = ""
    @State private var isSending = false
    @State private var isSent = false
    @State private var errorText: String?
    @FocusState private var isCommentFocused: Bool
    @State private var contentHeight: CGFloat = 330
    @State private var topInset: CGFloat = 60
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    DatingTargetPreview(profile: profile, target: target, style: .large)
                    commentField
                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    sendButton
                        .padding(.top, 6)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) { topInset = $0 }
            .datingNavigationSubtitle(title: "Лайк", subtitle: profile.firstName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DatingCloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.height(topInset + contentHeight)])
        .presentationDragIndicator(.visible)
        .dismissesKeyboardOnTap($isCommentFocused)
        .interactiveDismissDisabled(isSending)
        .sensoryFeedback(.success, trigger: isSent)
    }

    private var commentField: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextField("Написать что-нибудь", text: $comment, axis: .vertical)
                .lineLimit(1...4)
                .focused($isCommentFocused)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .background(Color(UIColor.tertiarySystemFill), in: .rect(cornerRadius: DatingMetrics.innerRadius))
                .onChange(of: comment) { oldValue, newValue in
                    if newValue.hasSuffix("\n"), newValue.count == oldValue.count + 1 {
                        comment = oldValue
                        Task { await send() }
                        return
                    }
                    if newValue.count > DatingRules.commentLimit {
                        comment = String(newValue.prefix(DatingRules.commentLimit))
                    }
                }
                .submitLabel(.send)
            Text(comment.isEmpty
                 ? "Можно и без этого."
                 : "\(comment.count) из \(DatingRules.commentLimit)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity, alignment: comment.isEmpty ? .leading : .trailing)
        }
    }

    private var sendButton: some View {
        Button {
            Task { await send() }
        } label: {
            HStack(spacing: 8) {
                DatingButtonIcon(systemImage: isSent ? "heart.fill" : "heart", isBusy: isSending && !isSent)
                Text(isSent ? "Отправлено" : "Отправить лайк")
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        .datingProminentButtonStyle()
        .controlSize(.extraLarge)
        .allowsHitTesting(!isSending)
    }

    private func send() async {
        guard !isSending else { return }
        isSending = true
        errorText = nil
        do {
            let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
            try await store.like(profile, target: target, comment: trimmed.isEmpty ? nil : trimmed)
            withAnimation(.bouncy) { isSent = true }
            onSent()
            dismiss()
        } catch {
            isSending = false
            errorText = DatingStore.message(for: error)
        }
    }
}

struct DatingTargetPreview: View {
    enum Style {
        case large
        case compact
    }

    let profile: DatingProfile
    let target: DatingLikeTarget
    let style: Style

    var body: some View {
        switch target {
        case let .photo(id):
            let photo = profile.photos.first { $0.id == id } ?? profile.mainPhoto
            Color.clear
                .aspectRatio(DatingMetrics.photoAspect, contentMode: .fit)
                .frame(width: style == .large ? 116 : 52)
                .overlay { DatingPhotoView(photo: photo) }
                .clipShape(.rect(cornerRadius: style == .large ? DatingMetrics.innerRadius : 10))
                .frame(maxWidth: style == .large ? .infinity : nil)
                .accessibilityLabel("Фото")
        case let .prompt(id):
            let answer = profile.answers.first { $0.promptID == id }
            VStack(alignment: .leading, spacing: style == .large ? 8 : 4) {
                Text(DatingCatalog.promptText(id))
                    .font(style == .large ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(answer?.answer ?? "Ответ изменён")
                    .font(style == .large ? .title3.weight(.semibold) : .subheadline.weight(.medium))
                    .lineLimit(style == .large ? 4 : 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(style == .large ? 18 : 12)
            .background(Color(UIColor.tertiarySystemFill), in: .rect(cornerRadius: style == .large ? DatingMetrics.innerRadius : DatingMetrics.thumbRadius))
            .accessibilityElement(children: .combine)
        }
    }
}

struct DatingButtonIcon: View {
    let systemImage: String
    let isBusy: Bool

    var body: some View {
        ZStack {
            Image(systemName: systemImage)
                .contentTransition(.symbolEffect(.replace))
                .opacity(isBusy ? 0 : 1)
            if isBusy {
                ProgressView()
                    .controlSize(.regular)
                    .tint(.white)
            }
        }
        .frame(width: 24, height: 24)
    }
}
