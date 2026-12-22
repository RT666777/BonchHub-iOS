import Foundation

@MainActor
final class FeedImpressionTracker {
    static let minimumDwell: TimeInterval = 1
    static let flushInterval: Duration = .seconds(20)
    static let batchLimit = 100

    private struct Visible {
        let since: Date
        let position: Int?
    }

    private struct Batch: Codable {
        let id: String
        let items: [FeedViewRecord]
    }

    private var visible: [Int: Visible] = [:]
    private var pending: [Int: FeedViewRecord] = [:]
    private var inFlight: Batch?
    private var flushTask: Task<Void, Never>?
    private let backend: () -> any FeedBackend
    private let defaults: UserDefaults
    private static let storageKey = "feedPendingViews"

    init(backend: @escaping () -> any FeedBackend, defaults: UserDefaults = .standard) {
        self.backend = backend
        self.defaults = defaults
        restore()
    }

    func rowAppeared(postID: Int, position: Int?) {
        guard visible[postID] == nil else { return }
        visible[postID] = Visible(since: .now, position: position)
    }

    func rowDisappeared(postID: Int) {
        guard let entry = visible.removeValue(forKey: postID) else { return }
        let dwell = Date.now.timeIntervalSince(entry.since)
        guard dwell >= Self.minimumDwell else { return }
        add(postID: postID, dwellMs: Int(dwell * 1000), position: entry.position, opened: false)
    }

    func opened(postID: Int) {
        add(postID: postID, dwellMs: 0, position: nil, opened: true)
    }

    func endSession() {
        for postID in Array(visible.keys) {
            rowDisappeared(postID: postID)
        }
        Task { await flush() }
    }

    func flush() async {
        flushTask?.cancel()
        flushTask = nil
        let batch: Batch
        if let inFlight {
            batch = inFlight
        } else {
            guard !pending.isEmpty else { return }
            let items = Array(pending.values.prefix(Self.batchLimit))
            for item in items { pending.removeValue(forKey: item.postID) }
            batch = Batch(id: UUID().uuidString.replacingOccurrences(of: "-", with: ""), items: items)
            inFlight = batch
            persist()
        }
        do {
            try await backend().recordViews(batchID: batch.id, items: batch.items)
            inFlight = nil
            persist()
            if !pending.isEmpty { scheduleFlush() }
        } catch {
            scheduleFlush()
        }
    }

    private func add(postID: Int, dwellMs: Int, position: Int?, opened: Bool) {
        var record = pending[postID] ?? FeedViewRecord(postID: postID, dwellMs: 0, position: position, opened: false)
        record.dwellMs += dwellMs
        record.opened = record.opened || opened
        if let position {
            record.position = min(record.position ?? position, position)
        }
        pending[postID] = record
        persist()
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: Self.flushInterval)
            guard !Task.isCancelled else { return }
            self?.flushTask = nil
            await self?.flush()
        }
    }

    private struct Stored: Codable {
        let inFlight: Batch?
        let pending: [FeedViewRecord]
    }

    private func persist() {
        let stored = Stored(inFlight: inFlight, pending: Array(pending.values))
        defaults.set(try? JSONEncoder().encode(stored), forKey: Self.storageKey)
    }

    private func restore() {
        guard let data = defaults.data(forKey: Self.storageKey),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else {
            return
        }
        inFlight = stored.inFlight
        pending = Dictionary(stored.pending.map { ($0.postID, $0) }, uniquingKeysWith: { lhs, _ in lhs })
        if inFlight != nil || !pending.isEmpty {
            scheduleFlush()
        }
    }
}
