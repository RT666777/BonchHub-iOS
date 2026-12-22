import Foundation

struct LKRevisionLedger {
    struct Ticket {
        let resource: LKResource
        fileprivate let signals: Int
        fileprivate let revision: String?
    }

    private struct Entry {
        var serverRevision: String?
        var appliedRevision: String?
        var isDirty = false
        var signals = 0
    }

    private var entries: [LKResource: Entry] = [:]

    init(appliedRevisions: [LKResource: String] = [:]) {
        for (resource, revision) in appliedRevisions {
            var entry = Entry()
            entry.appliedRevision = revision
            entries[resource] = entry
        }
    }

    var appliedRevisions: [LKResource: String] {
        entries.compactMapValues(\.appliedRevision)
    }

    func isStale(_ resource: LKResource) -> Bool {
        guard let entry = entries[resource] else { return true }
        if entry.isDirty { return true }
        guard let serverRevision = entry.serverRevision else { return true }
        return serverRevision != entry.appliedRevision
    }

    mutating func markChanged(_ resource: LKResource) {
        var entry = entries[resource] ?? Entry()
        entry.isDirty = true
        entry.signals &+= 1
        entries[resource] = entry
    }

    mutating func apply(_ revisions: [(resource: LKResource, revision: String?)]) -> [LKResource] {
        var changed: [LKResource] = []

        for (resource, revision) in revisions {
            var entry = entries[resource] ?? Entry()
            let previouslyKnown = entry.serverRevision
            entry.serverRevision = revision

            if let revision, revision != previouslyKnown, revision != entry.appliedRevision {
                entry.isDirty = true
                entry.signals &+= 1
                changed.append(resource)
            }
            entries[resource] = entry
        }

        return changed
    }

    func ticket(for resource: LKResource) -> Ticket {
        let entry = entries[resource] ?? Entry()
        return Ticket(resource: resource, signals: entry.signals, revision: entry.serverRevision)
    }

    @discardableResult
    mutating func commit(_ ticket: Ticket) -> Bool {
        var entry = entries[ticket.resource] ?? Entry()

        guard entry.signals == ticket.signals else { return false }

        if let revision = ticket.revision {
            entry.appliedRevision = revision
        }
        entry.isDirty = false
        entries[ticket.resource] = entry
        return true
    }
}
