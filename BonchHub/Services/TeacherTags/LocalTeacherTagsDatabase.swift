import Foundation

actor LocalTeacherTagsDatabase: TeacherTagsRepository {
    private let directory: @Sendable () -> URL?
    private let seedsCommunity: Bool
    private let limits: TeacherTagLimits
    private var cached: (url: URL, storage: Storage)?

    init(
        directory: @escaping @Sendable () -> URL?,
        seedsCommunity: Bool,
        limits: TeacherTagLimits = .standard
    ) {
        self.directory = directory
        self.seedsCommunity = seedsCommunity
        self.limits = limits
    }

    func snapshot(teacherID: Int, voterID: String?) async throws -> TeacherTagsSnapshot {
        makeSnapshot(load().storage, teacherID: teacherID, voterID: voterID)
    }

    func replaceVotes(
        _ update: TeacherTagVotesUpdate,
        teacherID: Int,
        voterID: String
    ) async throws -> TeacherTagsSnapshot {
        try mutate { storage in
            let visible = visibleTags(storage, teacherID: teacherID, voterID: voterID)
            let visibleByID = Dictionary(uniqueKeysWithValues: visible.map { ($0.id, $0) })

            var desired: [String: TeacherTagSplitVote] = [:]
            for (tagID, vote) in update.votes where !vote.isEmpty {
                guard let tag = visibleByID[tagID] else { continue }
                let current = splitVote(storage, voterID: voterID, teacherID: teacherID, tagID: tagID)

                if tag.isPendingReview {
                    if vote.undivided == .agree { desired[tagID] = .both(.agree) }
                } else if !tag.splitsByLessonKind, let undivided = vote.undivided {
                    desired[tagID] = current?.undivided == undivided ? current : .both(undivided)
                } else {
                    desired[tagID] = vote
                }
            }

            var creations: [String] = []
            var seenKeys = Set<String>()
            for rawTitle in update.newCustomTitles {
                let title = try Self.validatedTitle(rawTitle)
                let key = TeacherTagTitle.key(title)
                guard seenKeys.insert(key).inserted else { continue }

                if let existing = visible.first(where: { TeacherTagTitle.key($0.title) == key }) {
                    desired[existing.id] = .both(.agree)
                } else if let record = storage.customTags.first(where: {
                    $0.teacherID == teacherID && ($0.id == TeacherTagCatalog.customTagID(forTitle: title) || TeacherTagTitle.key($0.title) == key)
                }) {
                    guard record.status == .pending else { throw TeacherTagsRepositoryError.titleBlocked(title) }
                    desired[record.id] = .both(.agree)
                } else {
                    creations.append(title)
                }
            }

            let withdrawn = storage.customTags.filter {
                $0.teacherID == teacherID && $0.status == .pending && $0.authorID == voterID
                    && desired[$0.id]?.undivided != .agree
            }

            if !creations.isEmpty {
                let customCount = authoredCustomCount(storage, teacherID: teacherID, voterID: voterID) - withdrawn.count + creations.count
                if customCount > limits.maxCustomTags {
                    throw TeacherTagsRepositoryError.limitReached(.customTags(limits.maxCustomTags))
                }
            }
            try checkVoteLimit(.agree, storage: storage, teacherID: teacherID, voterID: voterID,
                               visibleIDs: Set(visibleByID.keys), desired: desired, extra: creations.count)
            try checkVoteLimit(.disagree, storage: storage, teacherID: teacherID, voterID: voterID,
                               visibleIDs: Set(visibleByID.keys), desired: desired, extra: 0)

            storage.votes.removeAll {
                $0.voterID == voterID && $0.teacherID == teacherID && visibleByID[$0.tagID] != nil
            }
            for (tagID, vote) in desired {
                storage.votes.append(contentsOf: VoteRecord.records(
                    for: vote, voterID: voterID, teacherID: teacherID, tagID: tagID
                ))
            }
            for record in withdrawn {
                removeCustomTag(record.id, teacherID: teacherID, from: &storage)
            }
            for title in creations {
                createCustomTag(title: title, teacherID: teacherID, voterID: voterID, in: &storage)
            }

            return makeSnapshot(storage, teacherID: teacherID, voterID: voterID)
        }
    }

    private func checkVoteLimit(
        _ vote: TeacherTagVote,
        storage: Storage,
        teacherID: Int,
        voterID: String,
        visibleIDs: Set<String>,
        desired: [String: TeacherTagSplitVote],
        extra: Int
    ) throws {
        let limit = vote == .agree ? limits.maxAgree : limits.maxDisagree
        let before = Set(storage.votes.filter {
            $0.voterID == voterID && $0.teacherID == teacherID && $0.value == vote && visibleIDs.contains($0.tagID)
        }.map(\.tagID)).count
        let after = desired.values.filter { $0.has(vote) }.count + extra

        if after > limit, after > before {
            throw TeacherTagsRepositoryError.limitReached(vote == .agree ? .agree(limit) : .disagree(limit))
        }
    }

    private func authoredCustomCount(_ storage: Storage, teacherID: Int, voterID: String) -> Int {
        storage.customTags.filter {
            $0.teacherID == teacherID && $0.authorID == voterID && $0.status != .rejected
                && !storage.hiddenTags.contains(TagRef(teacherID: teacherID, tagID: $0.id))
        }.count
    }

    func report(
        tagID: String,
        reason: TeacherTagReportReason,
        teacherID: Int,
        voterID: String
    ) async throws -> TeacherTagsSnapshot {
        try mutate { storage in
            guard let tag = visibleTags(storage, teacherID: teacherID, voterID: voterID).first(where: { $0.id == tagID }) else {
                throw TeacherTagsRepositoryError.tagNotFound
            }
            let isOwn = storage.customTags.contains { $0.teacherID == teacherID && $0.id == tagID && $0.authorID == voterID }
            guard tag.category == .custom, !tag.isPendingReview, !isOwn else {
                throw TeacherTagsRepositoryError.refused("На этот тег нельзя пожаловаться. Если он неверен, выберите «Это не так».")
            }

            storage.reports.append(ReportRecord(
                id: UUID().uuidString,
                teacherID: teacherID,
                tagID: tagID,
                tagTitle: tag.title,
                reason: reason,
                reporterID: voterID,
                createdAt: Date(),
                status: .open
            ))
            storage.hiddenForVoters.insert(VoterTagRef(voterID: voterID, teacherID: teacherID, tagID: tagID))
            storage.votes.removeAll { $0.voterID == voterID && $0.teacherID == teacherID && $0.tagID == tagID }

            return makeSnapshot(storage, teacherID: teacherID, voterID: voterID)
        }
    }

    private func effectiveCatalog(_ storage: Storage) -> [PresetRecord] {
        storage.catalog ?? TeacherTagCatalog.presets.map {
            PresetRecord(id: $0.id, title: $0.title, category: $0.category, isEnabled: true, splitsByLessonKind: $0.splitsByLessonKind)
        }
    }

    private func allPublicTags(_ storage: Storage, teacherID: Int) -> [TeacherTag] {
        let presets = effectiveCatalog(storage).filter(\.isEnabled).map(\.tag)
        let records = storage.customTags.filter { $0.teacherID == teacherID }
        let recordIDs = Set(records.map(\.id))
        let seeded = seedsCommunity
            ? Self.seededCustomTags(teacherID: teacherID).filter { !recordIDs.contains($0.id) }
            : []
        let approved = records.filter { $0.status == .approved }.map { $0.tag(visibility: .public) }

        return presets + seeded + approved
    }

    private func visibleTags(_ storage: Storage, teacherID: Int, voterID: String?) -> [TeacherTag] {
        var hidden = Set(storage.hiddenTags.filter { $0.teacherID == teacherID }.map(\.tagID))
        if let voterID {
            hidden.formUnion(storage.hiddenForVoters.filter { $0.voterID == voterID && $0.teacherID == teacherID }.map(\.tagID))
        }

        let pending = voterID.map { voterID in
            storage.customTags
                .filter { record in
                    record.teacherID == teacherID && record.status == .pending && (
                        record.authorID == voterID || storage.votes.contains {
                            $0.voterID == voterID && $0.teacherID == teacherID && $0.tagID == record.id && $0.value == .agree
                        }
                    )
                }
                .map { $0.tag(visibility: .pendingReview) }
        } ?? []

        return (allPublicTags(storage, teacherID: teacherID) + pending).filter { !hidden.contains($0.id) }
    }

    private func splitVote(_ storage: Storage, voterID: String, teacherID: Int, tagID: String) -> TeacherTagSplitVote? {
        var vote = TeacherTagSplitVote()
        var halves = TeacherTagSplitVote()
        for record in storage.votes where record.voterID == voterID && record.teacherID == teacherID && record.tagID == tagID {
            if let kind = record.lessonKind {
                halves[kind] = record.value
            } else {
                vote = .both(record.value)
            }
        }
        for kind in TeacherTagLessonKind.allCases where halves[kind] != nil {
            vote[kind] = halves[kind]
        }
        return vote.isEmpty ? nil : vote
    }

    private func scopedCounts(
        _ storage: Storage,
        teacherID: Int,
        tag: TeacherTag
    ) -> [TeacherTagLessonKind?: TeacherTagCounts] {
        var counts: [TeacherTagLessonKind?: TeacherTagCounts] = [:]

        if seedsCommunity, !storage.resetTags.contains(TagRef(teacherID: teacherID, tagID: tag.id)), !tag.isPendingReview {
            let agree = Self.seededAgreeCount(teacherID: teacherID, tag: tag)
            counts[nil] = TeacherTagCounts(
                agree: agree,
                disagree: Self.seededDisagreeCount(teacherID: teacherID, tagID: tag.id, agreeCount: agree)
            )
            if tag.splitsByLessonKind {
                for kind in Self.demoLessonKinds(teacherID: teacherID) {
                    counts[kind] = Self.seededKindCounts(teacherID: teacherID, tagID: tag.id, kind: kind)
                }
            }
        }

        for vote in storage.votes where vote.teacherID == teacherID && vote.tagID == tag.id {
            let scope = tag.splitsByLessonKind ? vote.lessonKind : nil
            switch vote.value {
            case .agree: counts[scope, default: .zero].agree += 1
            case .disagree: counts[scope, default: .zero].disagree += 1
            }
        }

        return counts
    }

    private func voteCounts(_ storage: Storage, teacherID: Int, tag: TeacherTag) -> (agree: Int, disagree: Int) {
        let counts = scopedCounts(storage, teacherID: teacherID, tag: tag).values
        return (counts.reduce(0) { $0 + $1.agree }, counts.reduce(0) { $0 + $1.disagree })
    }

    private func makeSnapshot(_ storage: Storage, teacherID: Int, voterID: String?) -> TeacherTagsSnapshot {
        var lessonKinds = Self.demoLessonKinds(teacherID: teacherID)

        let entries = visibleTags(storage, teacherID: teacherID, voterID: voterID).map { tag in
            let scoped = scopedCounts(storage, teacherID: teacherID, tag: tag)
            let everywhere = scoped[nil] ?? .zero
            var countsByKind: [TeacherTagLessonKind: TeacherTagCounts] = [:]
            if tag.splitsByLessonKind {
                for kind in TeacherTagLessonKind.allCases {
                    let own = scoped[kind] ?? .zero
                    countsByKind[kind] = TeacherTagCounts(
                        agree: everywhere.agree + own.agree,
                        disagree: everywhere.disagree + own.disagree
                    )
                    if storage.votes.contains(where: {
                        $0.teacherID == teacherID && $0.tagID == tag.id && $0.lessonKind == kind
                    }) {
                        lessonKinds.insert(kind)
                    }
                }
            }

            var vote = voterID.flatMap { splitVote(storage, voterID: $0, teacherID: teacherID, tagID: tag.id) }
            if !tag.splitsByLessonKind, let undivided = vote?.undivided {
                vote = .both(undivided)
            }
            let isAuthoredByMe = voterID.map { voterID in
                storage.customTags.contains { $0.teacherID == teacherID && $0.id == tag.id && $0.authorID == voterID }
            } ?? false

            return TeacherTagEntry(
                tag: tag,
                totals: TeacherTagCounts(
                    agree: scoped.values.reduce(0) { $0 + $1.agree },
                    disagree: scoped.values.reduce(0) { $0 + $1.disagree }
                ),
                countsByKind: countsByKind,
                vote: vote,
                isAuthoredByMe: isAuthoredByMe
            )
        }

        return TeacherTagsSnapshot(entries: entries, limits: limits, lessonKinds: lessonKinds)
    }

    private func createCustomTag(title: String, teacherID: Int, voterID: String, in storage: inout Storage) {
        let id = TeacherTagCatalog.customTagID(forTitle: title)
        storage.customTags.append(CustomTagRecord(
            teacherID: teacherID,
            id: id,
            title: title,
            authorID: voterID,
            createdAt: Date(),
            status: .pending,
            rejectionReason: nil
        ))
        storage.votes.append(VoteRecord(voterID: voterID, teacherID: teacherID, tagID: id, value: .agree, lessonKind: nil))
    }

    private func removeCustomTag(_ tagID: String, teacherID: Int, from storage: inout Storage) {
        storage.customTags.removeAll { $0.teacherID == teacherID && $0.id == tagID }
        storage.votes.removeAll { $0.teacherID == teacherID && $0.tagID == tagID }
    }

    private static func validatedTitle(_ raw: String) throws -> String {
        switch TeacherTagTitle.validate(raw) {
        case .success(let title): return title
        case .failure(let problem): throw TeacherTagsRepositoryError.invalidTitle(problem)
        }
    }

    private static func newPresetID() -> String {
        "preset." + UUID().uuidString.prefix(8).lowercased()
    }

    static let communityCustomTitles = [
        "Вопросы с места",
        "Бонусы за активность",
        "Истории из практики",
        "Быстро отвечает в почте",
        "Строг к опозданиям",
    ]

    static func seededCustomTags(teacherID: Int) -> [TeacherTag] {
        communityCustomTitles
            .filter { fnv1a("\(teacherID)|\($0)") % 100 < 30 }
            .map {
                TeacherTag(id: TeacherTagCatalog.customTagID(forTitle: $0), title: $0, category: .custom, visibility: .public)
            }
    }

    static func seededAgreeCount(teacherID: Int, tag: TeacherTag) -> Int {
        let hash = fnv1a("\(teacherID)|\(tag.id)")

        if tag.category == .custom {
            return communityCustomTitles.contains(tag.title) ? Int(hash % 12) + 3 : 0
        }
        guard hash % 100 < 35 else { return 0 }
        return Int((hash >> 16) % 40) + 1
    }

    static func seededDisagreeCount(teacherID: Int, tagID: String, agreeCount: Int) -> Int {
        guard agreeCount > 0 else { return 0 }
        let hash = fnv1a("\(teacherID)|\(tagID)|disagree")
        guard hash % 100 < 30 else { return 0 }
        return Int((hash >> 16) % UInt64(agreeCount + 2)) + 1
    }

    static func demoLessonKinds(teacherID: Int) -> Set<TeacherTagLessonKind> {
        [.lecture, .practice]
    }

    static func seededKindCounts(teacherID: Int, tagID: String, kind: TeacherTagLessonKind) -> TeacherTagCounts {
        let salted = "\(tagID)|\(kind.rawValue)"
        let hash = fnv1a("\(teacherID)|\(salted)")
        guard hash % 100 < 30 else { return .zero }
        let agree = Int((hash >> 16) % 15) + 1
        return TeacherTagCounts(
            agree: agree,
            disagree: seededDisagreeCount(teacherID: teacherID, tagID: salted, agreeCount: agree)
        )
    }

    private static func fnv1a(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    private static let fileName = "teacher_tags.json"

    private func load() -> (url: URL?, storage: Storage) {
        guard let url = directory()?.appendingPathComponent(Self.fileName) else { return (nil, Storage()) }
        if let cached, cached.url == url { return (url, cached.storage) }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let storage = (try? Data(contentsOf: url)).flatMap { try? decoder.decode(Storage.self, from: $0) } ?? Storage()
        cached = (url, storage)
        return (url, storage)
    }

    private func mutate<Result>(_ body: (inout Storage) throws -> Result) throws -> Result {
        let (url, current) = load()
        guard let url else { throw TeacherTagsRepositoryError.storageUnavailable }

        var storage = current
        let result = try body(&storage)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(storage).write(to: url, options: .atomic)
        } catch {
            throw TeacherTagsRepositoryError.storageUnavailable
        }

        cached = (url, storage)
        return result
    }
}

private extension LocalTeacherTagsDatabase {
    struct TagRef: Codable, Hashable {
        let teacherID: Int
        let tagID: String
    }

    struct VoterTagRef: Codable, Hashable {
        let voterID: String
        let teacherID: Int
        let tagID: String
    }

    struct PresetRecord: Codable {
        let id: String
        var title: String
        var category: TeacherTagCategory
        var isEnabled: Bool
        var splitsByLessonKind: Bool?

        var tag: TeacherTag {
            TeacherTag(
                id: id,
                title: title,
                category: category,
                visibility: .public,
                splitsByLessonKind: splitsByLessonKind
                    ?? TeacherTagCatalog.presets.first { $0.id == id }?.splitsByLessonKind
                    ?? false
            )
        }
    }

    struct CustomTagRecord: Codable {
        enum Status: String, Codable {
            case pending
            case approved
            case rejected
        }

        let teacherID: Int
        let id: String
        var title: String
        let authorID: String
        let createdAt: Date
        var status: Status
        var rejectionReason: String?

        func tag(visibility: TeacherTag.Visibility) -> TeacherTag {
            TeacherTag(id: id, title: title, category: .custom, visibility: visibility)
        }
    }

    struct VoteRecord: Codable {
        let voterID: String
        let teacherID: Int
        var tagID: String
        var value: TeacherTagVote
        var lessonKind: TeacherTagLessonKind?

        static func records(
            for vote: TeacherTagSplitVote,
            voterID: String,
            teacherID: Int,
            tagID: String
        ) -> [VoteRecord] {
            if vote.isUndivided {
                return vote.lecture.map {
                    [VoteRecord(voterID: voterID, teacherID: teacherID, tagID: tagID, value: $0, lessonKind: nil)]
                } ?? []
            }
            return TeacherTagLessonKind.allCases.compactMap { kind in
                vote[kind].map {
                    VoteRecord(voterID: voterID, teacherID: teacherID, tagID: tagID, value: $0, lessonKind: kind)
                }
            }
        }
    }

    struct ReportRecord: Codable {
        enum Status: String, Codable {
            case open
            case kept
            case tagHidden
        }

        let id: String
        let teacherID: Int
        let tagID: String
        let tagTitle: String
        let reason: TeacherTagReportReason
        let reporterID: String
        let createdAt: Date
        var status: Status

        var ref: TagRef { TagRef(teacherID: teacherID, tagID: tagID) }
    }

    struct Storage: Codable {
        var catalog: [PresetRecord]?
        var customTags: [CustomTagRecord] = []
        var votes: [VoteRecord] = []
        var reports: [ReportRecord] = []
        var hiddenTags: Set<TagRef> = []
        var resetTags: Set<TagRef> = []
        var hiddenForVoters: Set<VoterTagRef> = []

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            catalog = try container.decodeIfPresent([PresetRecord].self, forKey: .catalog)
            customTags = try container.decodeIfPresent([CustomTagRecord].self, forKey: .customTags) ?? []
            votes = try container.decodeIfPresent([VoteRecord].self, forKey: .votes) ?? []
            reports = try container.decodeIfPresent([ReportRecord].self, forKey: .reports) ?? []
            hiddenTags = try container.decodeIfPresent(Set<TagRef>.self, forKey: .hiddenTags) ?? []
            resetTags = try container.decodeIfPresent(Set<TagRef>.self, forKey: .resetTags) ?? []
            hiddenForVoters = try container.decodeIfPresent(Set<VoterTagRef>.self, forKey: .hiddenForVoters) ?? []
        }
    }
}
