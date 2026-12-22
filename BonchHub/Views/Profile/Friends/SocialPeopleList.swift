import Foundation
import SwiftUI

@MainActor
@Observable
final class SocialPeopleList {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var people: [SocialPerson] = []
    private(set) var phase: Phase = .idle
    private(set) var hasMore = false

    var retained: Set<String> = []

    @ObservationIgnored private let fetch: (_ offset: Int, _ limit: Int) async throws -> SocialPeoplePage
    @ObservationIgnored private var nextOffset: Int?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(fetch: @escaping (_ offset: Int, _ limit: Int) async throws -> SocialPeoplePage) {
        self.fetch = fetch
    }

    var isLoaded: Bool { phase == .loaded }
    var isEmpty: Bool { people.isEmpty }

    func loadIfNeeded() {
        guard phase == .idle || isFailed else { return }
        reload()
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    @discardableResult
    func reload() -> Task<Void, Never> {
        generation += 1
        let generation = generation
        task?.cancel()
        if people.isEmpty { phase = .loading }
        let limit = min(100, max(SocialService.pageSize, people.count))
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await self.fetch(0, limit)
                guard !Task.isCancelled, self.generation == generation else { return }
                self.apply(page, replacing: true)
            } catch where !error.isCancellation {
                guard self.generation == generation else { return }
                if self.people.isEmpty { self.phase = .failed(error.localizedDescription) }
            } catch {}
        }
        self.task = task
        return task
    }

    func loadMoreIfNeeded(after person: SocialPerson) {
        guard hasMore, task == nil || phase == .loaded, person.id == people.last?.id else { return }
        loadMore()
    }

    private func loadMore() {
        guard hasMore, let offset = nextOffset else { return }
        let generation = generation
        hasMore = false
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await self.fetch(offset, SocialService.pageSize)
                guard !Task.isCancelled, self.generation == generation else { return }
                self.apply(page, replacing: false)
            } catch where !error.isCancellation {
                guard self.generation == generation else { return }
                self.hasMore = true
            } catch {}
        }
    }

    func loadAll(cap: Int = 500) {
        guard hasMore, people.count < cap, let offset = nextOffset else { return }
        let generation = generation
        hasMore = false
        task = Task { [weak self] in
            guard let self else { return }
            var offset = offset
            while self.people.count < cap {
                guard let page = try? await self.fetch(offset, 100),
                      !Task.isCancelled, self.generation == generation else { return }
                self.apply(page, replacing: false)
                guard self.hasMore, let next = self.nextOffset else { return }
                self.hasMore = false
                offset = next
            }
            self.hasMore = true
        }
    }

    private func apply(_ page: SocialPeoplePage, replacing: Bool) {
        var fresh = page.users
        if replacing {
            let wasNew = Set(people.filter(\.isNew).map(\.id))
            for index in fresh.indices where wasNew.contains(fresh[index].id) {
                fresh[index].isNew = true
            }
            for (index, person) in people.enumerated()
            where retained.contains(person.id) && !fresh.contains(where: { $0.id == person.id }) {
                fresh.insert(person, at: min(index, fresh.count))
            }
        } else {
            let known = Set(people.map(\.id))
            fresh = people + fresh.filter { !known.contains($0.id) }
        }
        if fresh != people {
            withAnimation(.smooth(duration: 0.3)) { people = fresh }
        }
        hasMore = page.hasMore == true && page.nextOffset != nil
        nextOffset = page.nextOffset
        phase = .loaded
        task = nil
    }

    func update(_ userId: String, relation: SocialRelation) {
        guard let index = people.firstIndex(where: { $0.id == userId }) else { return }
        people[index].relation = relation
    }

    func remove(_ userId: String) {
        guard people.contains(where: { $0.id == userId }) else { return }
        withAnimation(.smooth(duration: 0.3)) {
            people.removeAll { $0.id == userId }
        }
    }

    func restore(_ person: SocialPerson, at index: Int) {
        guard !people.contains(where: { $0.id == person.id }) else { return }
        withAnimation(.smooth(duration: 0.3)) {
            people.insert(person, at: min(index, people.count))
        }
    }

    func index(of userId: String) -> Int? {
        people.firstIndex { $0.id == userId }
    }
}
