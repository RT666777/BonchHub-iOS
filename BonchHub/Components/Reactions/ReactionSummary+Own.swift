import Foundation

extension ReactionSummary {
    func settingMine(_ emoji: String?) -> ReactionSummary {
        var counts = counts
        if let previous = mine, let index = counts.firstIndex(where: { $0.emoji == previous }) {
            counts[index].count -= 1
        }
        if let emoji {
            if let index = counts.firstIndex(where: { $0.emoji == emoji }) {
                counts[index].count += 1
            } else {
                counts.append(ReactionCount(emoji: emoji, count: 1))
            }
        }
        counts.removeAll { $0.count <= 0 }
        counts = counts.enumerated()
            .sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            .map(\.element)
        return ReactionSummary(counts: counts, mine: emoji, version: version + 1, isMineKnown: true)
    }

    func toggling(_ emoji: String) -> ReactionSummary {
        let canonical = ChatReactionCatalog.canonical(emoji)
        return settingMine(mine == canonical ? nil : canonical)
    }
}
