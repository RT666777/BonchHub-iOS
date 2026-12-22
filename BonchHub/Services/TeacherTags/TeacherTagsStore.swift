import Combine
import Foundation

enum TeacherTagsBackend {
    nonisolated static let remote = RemoteTeacherTagsRepository()

    nonisolated static let demo = LocalTeacherTagsDatabase(
        directory: { demoDirectory },
        seedsCommunity: true
    )

    nonisolated static var student: any TeacherTagsRepository {
        DemoModeStore.isEnabled ? demo : remote
    }

    nonisolated private static var demoDirectory: URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("teacher_tags_demo", isDirectory: true)
    }
}

@MainActor
final class TeacherTagsStore: ObservableObject {
    static let shared = TeacherTagsStore(repository: { TeacherTagsBackend.student })

    struct Key: Hashable {
        let teacherID: Int
        let voterID: String?
    }

    struct Failure: Identifiable, Equatable {
        let id = UUID()
        let origin: UUID
        let message: String
    }

    @Published private(set) var boards: [Key: TeacherTagsBoard] = [:]
    @Published var failure: Failure?

    private let repository: @Sendable () -> any TeacherTagsRepository
    private var submissions: [Key: Task<Void, Never>] = [:]
    private var submissionGenerations: [Key: Int] = [:]
    private var demoModeObserver: AnyCancellable?

    init(repository: @escaping @Sendable () -> any TeacherTagsRepository) {
        self.repository = repository

        demoModeObserver = NotificationCenter.default.publisher(for: .demoModeDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.boards.removeAll()
                }
            }
    }

    func board(teacherID: Int, voterID: String?) -> TeacherTagsBoard? {
        boards[Key(teacherID: teacherID, voterID: voterID)]
    }

    func load(teacherID: Int, voterID: String?) async {
        await reload(Key(teacherID: teacherID, voterID: voterID))
    }

    func reloadLoadedBoards() async {
        for key in boards.keys {
            await reload(key)
        }
    }

    @discardableResult
    func setVote(
        _ vote: TeacherTagVote?,
        tagID: String,
        lens: TeacherTagLessonKind? = nil,
        teacherID: Int,
        voterID: String,
        origin: UUID
    ) -> TeacherTagLimitReached? {
        let key = Key(teacherID: teacherID, voterID: voterID)
        guard var board = boards[key],
              let entry = board.snapshot.entries.first(where: { $0.id == tagID })?.viewed(in: lens),
              !entry.tag.isPendingReview,
              entry.voteSetting(vote) != entry.vote else { return nil }

        if let limit = board.snapshot.limitReached(setting: vote, tagID: tagID, in: lens) {
            return limit
        }

        board.setMyVote(vote, tagID: tagID, in: lens)
        boards[key] = board

        let update = TeacherTagVotesUpdate(votes: board.snapshot.myVotes, newCustomTitles: [])
        submit(for: key, rearranging: false, origin: origin) { repository in
            try await repository.replaceVotes(update, teacherID: teacherID, voterID: voterID)
        }
        return nil
    }

    func commitSelection(
        agreements: Set<TeacherTagAgreement>,
        newCustomTitles: [String],
        teacherID: Int,
        voterID: String
    ) async throws {
        let key = Key(teacherID: teacherID, voterID: voterID)
        guard let board = boards[key] else { return }

        let update = TeacherTagVotesUpdate(
            votes: board.snapshot.votes(afterSelecting: agreements),
            newCustomTitles: newCustomTitles
        )

        let (generation, task) = enqueue(for: key) { repository in
            try await repository.replaceVotes(update, teacherID: teacherID, voterID: voterID)
        }
        let result = await task.result
        let isLatest = finish(generation: generation, for: key)

        switch result {
        case .success(let snapshot):
            guard isLatest, var board = boards[key] else { return }
            board.replaceSnapshot(snapshot, rearranging: true)
            boards[key] = board
        case .failure(let error):
            throw error
        }
    }

    func deleteCustomTag(tagID: String, teacherID: Int, voterID: String, origin: UUID) {
        let key = Key(teacherID: teacherID, voterID: voterID)
        guard var board = boards[key] else { return }

        board.removeEntry(tagID: tagID)
        boards[key] = board

        let update = TeacherTagVotesUpdate(votes: board.snapshot.myVotes, newCustomTitles: [])
        submit(for: key, rearranging: false, origin: origin) { repository in
            try await repository.replaceVotes(update, teacherID: teacherID, voterID: voterID)
        }
    }

    func report(tagID: String, reason: TeacherTagReportReason, teacherID: Int, voterID: String, origin: UUID) {
        let key = Key(teacherID: teacherID, voterID: voterID)
        guard var board = boards[key] else { return }

        board.removeEntry(tagID: tagID)
        boards[key] = board

        submit(for: key, rearranging: false, origin: origin) { repository in
            try await repository.report(tagID: tagID, reason: reason, teacherID: teacherID, voterID: voterID)
        }
    }

    private func reload(_ key: TeacherTagsStore.Key) async {
        guard submissions[key] == nil else { return }

        do {
            let snapshot = try await repository().snapshot(teacherID: key.teacherID, voterID: key.voterID)
            guard submissions[key] == nil else { return }
            boards[key] = TeacherTagsBoard(snapshot: snapshot)
        } catch {
        }
    }

    private func enqueue(
        for key: Key,
        _ operation: @escaping @Sendable (any TeacherTagsRepository) async throws -> TeacherTagsSnapshot
    ) -> (generation: Int, task: Task<TeacherTagsSnapshot, Error>) {
        let generation = (submissionGenerations[key] ?? 0) + 1
        submissionGenerations[key] = generation

        let previous = submissions[key]
        let repository = repository()

        let task = Task {
            await previous?.value
            return try await operation(repository)
        }
        submissions[key] = Task { _ = await task.result }
        return (generation, task)
    }

    private func finish(generation: Int, for key: Key) -> Bool {
        let isLatest = submissionGenerations[key] == generation
        if isLatest { submissions[key] = nil }
        return isLatest
    }

    private func submit(
        for key: Key,
        rearranging: Bool,
        origin: UUID,
        _ operation: @escaping @Sendable (any TeacherTagsRepository) async throws -> TeacherTagsSnapshot
    ) {
        let (generation, task) = enqueue(for: key, operation)

        Task { [weak self] in
            let result = await task.result
            self?.finishSubmission(result, generation: generation, for: key, rearranging: rearranging, origin: origin)
        }
    }

    private func finishSubmission(
        _ result: Result<TeacherTagsSnapshot, Error>,
        generation: Int,
        for key: Key,
        rearranging: Bool,
        origin: UUID
    ) {
        let isLatest = finish(generation: generation, for: key)

        switch result {
        case .success(let snapshot):
            guard isLatest, var board = boards[key] else { return }
            board.replaceSnapshot(snapshot, rearranging: rearranging)
            boards[key] = board

        case .failure(let error):
            if !error.isCancellation, !error.isShownAsRateLimitAlert {
                failure = Failure(origin: origin, message: error.localizedDescription)
            }
            guard isLatest else { return }
            Task { await reload(key) }
        }
    }
}
