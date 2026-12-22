import SwiftUI

extension AttributedString {
    nonisolated func linkingUsernameMentions() -> AttributedString {
        var result = self
        let plain = String(characters)
        let mentions = Username.mentions(in: plain)
        guard !mentions.isEmpty else { return self }

        for mention in mentions {
            guard let range = Range(mention.range, in: result),
                  result[range].link == nil,
                  let url = URL(string: Username.link(for: mention.username)) else {
                continue
            }
            result[range].link = url
        }
        return result
    }
}

struct MentionText: View {
    let text: String
    var mentionTint: Color = .accentColor

    var body: some View {
        Text(attributed)
            .tint(mentionTint)
            .environment(\.openURL, OpenURLAction(handler: handle))
    }

    private var attributed: AttributedString {
        AttributedString(text).linkingUsernameMentions()
    }

    private func handle(_ url: URL) -> OpenURLAction.Result {
        guard let link = DeepLink(url: url) else {
            return DeepLink.isAppScheme(url.absoluteString) ? .discarded : .systemAction
        }
        guard case let .user(username) = link.destination else {
            return .discarded
        }
        UserProfilePresenter.shared.open(username: username)
        return .handled
    }
}
