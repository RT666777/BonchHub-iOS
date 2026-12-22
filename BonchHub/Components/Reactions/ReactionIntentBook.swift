import Foundation

struct ReactionIntentBook {
    private var stored: [Int: ReactionSummary] = [:]
    private var intents: [Int: Intent] = [:]

    private struct Intent {
        var desired: String?
        var held: ReactionSummary?
    }

    func reactions(for id: Int) -> ReactionSummary? {
        guard let intent = intents[id] else { return stored[id] }
        return (stored[id] ?? .none).showing(mine: intent.desired)
    }

    func mine(for id: Int) -> String? {
        guard let shown = reactions(for: id), shown.isMineKnown else { return nil }
        return shown.mine
    }

    mutating func apply(_ reactions: ReactionSummary, id: Int) {
        if var intent = intents[id] {
            if (intent.held?.version ?? .min) <= reactions.version {
                intent.held = (intent.held ?? reactions).merged(with: reactions)
                intents[id] = intent
            }
            return
        }
        stored[id] = (stored[id] ?? reactions).merged(with: reactions)
    }

    mutating func begin(id: Int, desired: String?) {
        intents[id, default: Intent(desired: desired)].desired = desired
    }

    func desired(id: Int) -> String?? {
        intents[id].map(\.desired)
    }

    @discardableResult
    mutating func applyResponse(_ reactions: ReactionSummary, id: Int) -> Bool {
        stored[id] = (stored[id] ?? reactions).merged(with: reactions)
        guard let intent = intents[id] else { return true }
        guard intent.desired == reactions.mine else { return false }

        intents[id] = nil
        if let held = intent.held {
            stored[id] = stored[id]?.merged(with: held)
        }
        return true
    }

    mutating func abandon(id: Int) {
        guard let intent = intents.removeValue(forKey: id) else { return }
        if let held = intent.held {
            stored[id] = (stored[id] ?? held).merged(with: held)
        }
    }
}
