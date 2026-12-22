import SwiftUI

struct AnnouncementRichTextView: View {
    let content: AnnouncementRichText
    var onInAppLink: ((DeepLink) -> Void)? = nil

    @Environment(\.openDeepLink) private var openDeepLink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(content.blocks) { block in
                blockView(block)
                    .padding(.top, topSpacing(for: block))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction(handler: handleLinkTap))
        .tint(.accentColor)
    }

    @ViewBuilder
    private func blockView(_ block: AnnouncementRichText.Block) -> some View {
        Text(block.text)
            .font(font(for: block.kind))
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }

    private func font(for kind: AnnouncementRichText.Block.Kind) -> Font {
        switch kind {
        case .heading: return .title3.weight(.bold)
        case .subheading: return .headline
        case .paragraph: return .body
        }
    }

    private func topSpacing(for block: AnnouncementRichText.Block) -> CGFloat {
        guard block.id != content.blocks.first?.id else { return 0 }
        switch block.kind {
        case .heading: return 20
        case .subheading: return 16
        case .paragraph: return 10
        }
    }

    private func handleLinkTap(_ url: URL) -> OpenURLAction.Result {
        if let deepLink = DeepLink(url: url) {
            if let onInAppLink {
                onInAppLink(deepLink)
            } else {
                openDeepLink(deepLink)
            }
            return .handled
        }
        if DeepLink.isAppScheme(url.absoluteString) {
            return .discarded
        }
        return .systemAction
    }
}
