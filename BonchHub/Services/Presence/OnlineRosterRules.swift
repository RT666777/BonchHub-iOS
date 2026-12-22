import Foundation

nonisolated enum OnlineRosterReconciler {
    static func merged<Member>(
        current: [Member],
        fetched: [Member],
        id: (Member) -> String
    ) -> [Member] {
        var fetchedById: [String: Member] = [:]
        fetchedById.reserveCapacity(fetched.count)
        for member in fetched where fetchedById[id(member)] == nil {
            fetchedById[id(member)] = member
        }

        var kept: [Member] = []
        kept.reserveCapacity(fetched.count)
        var keptIds = Set<String>()
        for member in current {
            let memberId = id(member)
            guard let fresh = fetchedById[memberId] else { continue }
            guard keptIds.insert(memberId).inserted else { continue }
            kept.append(fresh)
        }

        var newcomers: [Member] = []
        for member in fetched where keptIds.insert(id(member)).inserted {
            newcomers.append(member)
        }
        return newcomers + kept
    }
}

nonisolated struct OnlineRosterLedger<Member: Equatable> {
    enum Event {
        case join(Member, seq: Int)
        case leave(id: String, seq: Int)

        var seq: Int {
            switch self {
            case let .join(_, seq), let .leave(_, seq):
                return seq
            }
        }
    }

    let limit: Int
    private let id: (Member) -> String

    private(set) var members: [Member] = []
    private(set) var isTruncated = false

    private var baseline: Int?
    private var versions: [String: Int] = [:]
    private var pending: [Event]?

    init(limit: Int, id: @escaping (Member) -> String) {
        self.limit = max(1, limit)
        self.id = id
    }

    var hasRoomForUnseen: Bool {
        isTruncated && members.count < limit
    }

    mutating func beginSnapshot() {
        if pending == nil {
            pending = []
        }
    }

    mutating func cancelSnapshot() {
        pending = nil
    }

    @discardableResult
    mutating func applySnapshot(_ fetched: [Member], seq: Int?) -> Bool {
        let before = members
        let replay = pending ?? []
        pending = nil

        members = OnlineRosterReconciler.merged(current: members, fetched: fetched, id: id)
        isTruncated = fetched.count >= limit
        trimToLimit()
        baseline = seq
        versions.removeAll()

        for event in replay.sorted(by: { $0.seq < $1.seq }) {
            applyNow(event)
        }
        return members != before
    }

    @discardableResult
    mutating func apply(_ event: Event) -> Bool {
        pending?.append(event)
        let before = members
        applyNow(event)
        return members != before
    }

    private mutating func applyNow(_ event: Event) {
        let subject: String
        switch event {
        case let .join(member, _):
            subject = id(member)
        case let .leave(memberId, _):
            subject = memberId
        }
        if let baseline, event.seq <= baseline {
            return
        }
        if let known = versions[subject], event.seq <= known {
            return
        }
        versions[subject] = event.seq

        switch event {
        case let .join(member, _):
            if let index = members.firstIndex(where: { id($0) == subject }) {
                members[index] = member
            } else {
                members.insert(member, at: 0)
                trimToLimit()
            }
        case .leave:
            members.removeAll { id($0) == subject }
        }
    }

    private mutating func trimToLimit() {
        guard members.count > limit else { return }
        members.removeLast(members.count - limit)
        isTruncated = true
    }
}

nonisolated struct OnlineRosterName: Equatable {
    let id: String
    let firstName: String
    let lastName: String
    let fallback: String
}

nonisolated enum OnlineUserLabels {
    static func shortNames(for members: [OnlineRosterName]) -> [String: String] {
        var baseNames: [String: String] = [:]
        var occurrences: [String: Int] = [:]

        for member in members {
            let trimmed = member.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? member.fallback : trimmed
            baseNames[member.id] = name
            occurrences[name.lowercased(), default: 0] += 1
        }

        var labels: [String: String] = [:]
        labels.reserveCapacity(members.count)
        for member in members {
            guard let name = baseNames[member.id] else { continue }
            guard
                occurrences[name.lowercased(), default: 0] > 1,
                let initial = member.lastName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .first
            else {
                labels[member.id] = name
                continue
            }
            labels[member.id] = "\(name) \(initial)."
        }
        return labels
    }
}
