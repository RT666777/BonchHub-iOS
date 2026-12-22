import Foundation
import Combine
import SwiftUI

@MainActor
class DiaryViewModel: ObservableObject {
    enum FetchTrigger {
        case initial
        case background
        case pullToRefresh
        
        var shouldShowBlockingLoader: Bool {
            self == .initial
        }
        
        var minimumVisibleDuration: TimeInterval {
            switch self {
            case .initial:
                return 0.7
            case .pullToRefresh:
                return 0.55
            case .background:
                return 0
            }
        }
        
        var shouldApplyResultAfterRefreshCompletes: Bool {
            self == .pullToRefresh
        }
        
        var shouldHighlightNewBadges: Bool {
            self != .pullToRefresh
        }
        
        var contentAnimation: Animation? {
            switch self {
            case .initial, .background:
                return .snappy(duration: 0.35)
            case .pullToRefresh:
                return .easeInOut(duration: 0.25)
            }
        }
    }

    @Published var subjects: [DiarySubject] = []
    @Published var isLoading = false
    @Published var errorMessage: String? = nil
    
    @Published var isReplaying = false
    @Published var replayId = UUID()
    
    @Published var showTrophy: Bool
    
    private var userId: String
    private var currentCacheNamespace: String
    private var cacheKey: String { "diary_cache_\(currentCacheNamespace)_\(userId)" }
    private var trophySeenKey: String { "hasSeenDiaryTrophy_\(currentCacheNamespace)" }
    private var cachedGroupedEntries: [String: [JournalEntry]] = [:]
    private var badgeAnimationCycle = 0
    private let updates = LKUpdatesStore.shared
    private var updatesCancellable: AnyCancellable?
    
    init(userId: String) {
        self.userId = userId
        self.currentCacheNamespace = DemoModeStore.cacheNamespace
        self.showTrophy = UserDefaults.standard.bool(forKey: "hasSeenDiaryTrophy_\(DemoModeStore.cacheNamespace)")
        loadFromCache()
        observeUpdates()
    }

    private func observeUpdates() {
        updatesCancellable = updates.changes
            .filter { $0 == .journal }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.fetchDiary(trigger: .background)
                }
            }
    }

    func shouldLoadOnAppear() async -> Bool {
        if subjects.isEmpty { return true }
        return await updates.shouldReload(.journal)
    }
    
    func updateUserId(_ newId: String) {
        let newNamespace = DemoModeStore.cacheNamespace
        let didChangeContext = self.userId != newId || self.currentCacheNamespace != newNamespace
        
        self.showTrophy = UserDefaults.standard.bool(forKey: "hasSeenDiaryTrophy_\(newNamespace)")
        
        guard didChangeContext else { return }
        
        self.userId = newId
        self.currentCacheNamespace = newNamespace
        self.badgeAnimationCycle += 1
        self.cachedGroupedEntries = [:]
        self.subjects = []
        
        guard !newId.isEmpty else { return }
        loadFromCache()
    }
    
    func fetchDiary(trigger: FetchTrigger = .background) async {
        if trigger.shouldShowBlockingLoader && subjects.isEmpty {
            isLoading = true
        }
        errorMessage = nil
        let fetchStartTime = Date()
        var fetchedEntries: [JournalEntry]?
        
        if !userId.isEmpty {
            do {
                if DemoModeStore.isEnabled {
                    fetchedEntries = DemoDataFactory.diaryEntries()
                } else {
                    let request = GetJournalRequest(userId: userId)
                    let response: JournalResponse = try await updates.track(.journal) {
                        try await LKAccess.shared.perform(
                            "journal",
                            server: {
                                try await APIClient.shared.performRequest(
                                    endpoint: "get_journal",
                                    method: "POST",
                                    body: request
                                ) as JournalResponse
                            },
                            phone: { try await LKDirectService.journal($0) },
                            isStale: { LKAccess.isStale(isCached: $0.is_cached, updatedAt: $0.updated_at) }
                        )
                    }
                    fetchedEntries = response.data
                }
            } catch {
                if trigger.shouldShowBlockingLoader {
                    self.errorMessage = "Не удалось загрузить дневник: \(error.localizedDescription)"
                }
                print("Diary fetch error: \(error)")
            }
        }
        
        let elapsedTime = Date().timeIntervalSince(fetchStartTime)
        let minimumLoadingTime = trigger.minimumVisibleDuration
        if elapsedTime < minimumLoadingTime {
            let delay = minimumLoadingTime - elapsedTime
            try? await Task.sleep(for: .seconds(delay))
        }
        
        let applyResult = { [self] in
            if let fetchedEntries {
                saveToCache(entries: fetchedEntries)
                applyEntries(
                    fetchedEntries,
                    isInitialLoad: false,
                    shouldHighlightNewBadges: trigger.shouldHighlightNewBadges,
                    animation: trigger.contentAnimation
                )
            }
        }
        
        if trigger.shouldApplyResultAfterRefreshCompletes {
            try? await Task.sleep(for: .milliseconds(120))
            applyResult()
        } else {
            applyResult()
        }
        
        if trigger.shouldShowBlockingLoader {
            withAnimation(.easeInOut(duration: 0.3)) {
                isLoading = false
            }
        } else {
            isLoading = false
        }
        
        LeaderboardCache.prewarmCache()
    }
    
    private func handleBadgeAnimationLifecycle() {
        badgeAnimationCycle += 1
        let cycle = badgeAnimationCycle
        let animationDuration = badgeAnimationDuration(for: subjects)
        
        if subjects.contains(where: { subject in
            subject.badges.contains(where: \.isNew)
        }) {
            scheduleBadgeSettle(after: animationDuration, cycle: cycle)
        }
        
        checkAndShowTrophy(after: animationDuration, cycle: cycle)
    }
    
    private func checkAndShowTrophy(after animationDuration: TimeInterval, cycle: Int) {
        let hasSeenTrophy = UserDefaults.standard.bool(forKey: trophySeenKey)
        
        guard !hasSeenTrophy else { return }

        Task {
            try? await Task.sleep(for: .seconds(animationDuration))
            await MainActor.run {
                guard self.badgeAnimationCycle == cycle else { return }
                withAnimation {
                    self.showTrophy = true
                }
                UserDefaults.standard.set(true, forKey: self.trophySeenKey)
            }
        }
    }
    
    private func applyEntries(
        _ entries: [JournalEntry],
        isInitialLoad: Bool,
        shouldHighlightNewBadges: Bool,
        animation: Animation?
    ) {
        let groupedBySubject = Dictionary(grouping: entries, by: { $0.subject })
        let sortedSubjectNames = groupedBySubject.keys.sorted()
        
        var newSubjects: [DiarySubject] = []
        var globalNewItemCounter = 0
        
        for subjectName in sortedSubjectNames {
            let subjectEntries = groupedBySubject[subjectName]!
            let sortedEntries = sortedJournalEntries(subjectEntries)
            let cachedEntries = isInitialLoad ? sortedEntries : sortedJournalEntries(cachedGroupedEntries[subjectName] ?? [])
            let cachedOccurrences = buildEntryOccurrences(from: cachedEntries)
            
            var badges: [DiaryBadgeItem] = []
            var currentOccurrences: [String: Int] = [:]
            
            for entry in sortedEntries {
                var cellID: String?
                for mark in DiaryBadgeItem.marks(inCell: entry.mark) {
                    let entryKey = markIdentityKey(date: entry.date, mark: mark)
                    let occurrenceIndex = currentOccurrences[entryKey, default: 0]
                    currentOccurrences[entryKey] = occurrenceIndex + 1
                    let cachedOccurrenceCount = cachedOccurrences[entryKey, default: 0]
                    let isNew = shouldHighlightNewBadges && !isInitialLoad && occurrenceIndex >= cachedOccurrenceCount

                    var newIndex: Int? = nil
                    if isNew {
                        newIndex = globalNewItemCounter
                        globalNewItemCounter += 1
                    }

                    let id = "\(subjectName)_\(entryKey)_\(occurrenceIndex)"
                    badges.append(DiaryBadgeItem(
                        id: id,
                        mark: mark,
                        type: mark.lowercased() == "н" ? .absence : .grade,
                        isNew: isNew,
                        newIndex: newIndex,
                        date: entry.date,
                        cellID: cellID ?? id
                    ))
                    if cellID == nil { cellID = id }
                }
            }
            newSubjects.append(DiarySubject(name: subjectName, badges: badges))
        }
        
        if self.subjects != newSubjects {
            if let animation {
                withAnimation(animation) {
                    self.subjects = newSubjects
                }
            } else {
                let transaction = Transaction(animation: nil)
                withTransaction(transaction) {
                    self.subjects = newSubjects
                }
            }
        }
        
        if !isInitialLoad {
            self.cachedGroupedEntries = groupedBySubject
        }

        handleBadgeAnimationLifecycle()
    }

    private func sortedJournalEntries(_ entries: [JournalEntry]) -> [JournalEntry] {
        entries.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.mark != $1.mark { return $0.mark < $1.mark }
            return $0.subject < $1.subject
        }
    }

    private func buildEntryOccurrences(from entries: [JournalEntry]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for entry in entries {
            for mark in DiaryBadgeItem.marks(inCell: entry.mark) {
                counts[markIdentityKey(date: entry.date, mark: mark), default: 0] += 1
            }
        }
        return counts
    }

    private func markIdentityKey(date: String, mark: String) -> String {
        "\(date)|\(mark)"
    }
    
    private func loadFromCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let cachedEntries = try? JSONDecoder().decode([JournalEntry].self, from: data) else {
            return
        }
        
        self.cachedGroupedEntries = Dictionary(grouping: cachedEntries, by: { $0.subject })
        applyEntries(
            cachedEntries,
            isInitialLoad: true,
            shouldHighlightNewBadges: false,
            animation: nil
        )
    }
    
    private func saveToCache(entries: [JournalEntry]) {
        if let encoded = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(encoded, forKey: cacheKey)
        }
    }
    
    private func badgeAnimationDuration(for subjects: [DiarySubject]) -> TimeInterval {
        let maxIndex = subjects.flatMap(\.badges).compactMap(\.newIndex).max() ?? 0
        let maxDelay = Double(maxIndex) * 0.15
        return maxDelay > 0 ? maxDelay + 0.4 : 0.5
    }
    
    private func scheduleBadgeSettle(after delay: TimeInterval, cycle: Int) {
        Task {
            try? await Task.sleep(for: .seconds(delay))
            await MainActor.run {
                guard self.badgeAnimationCycle == cycle else { return }
                self.subjects = self.subjects.map { subject in
                    DiarySubject(
                        name: subject.name,
                        badges: subject.badges.map { $0.with(isNew: false, newIndex: nil) }
                    )
                }
            }
        }
    }
    
    func triggerReplayAll() {
        guard !isReplaying && !isLoading && !subjects.isEmpty else { return }
        
        isReplaying = true
        
        var globalCounter = 0
        var replayedSubjects = subjects
        
        for i in replayedSubjects.indices {
            for j in replayedSubjects[i].badges.indices {
                replayedSubjects[i].badges[j] = replayedSubjects[i].badges[j].with(isNew: true, newIndex: globalCounter)
                globalCounter += 1
            }
        }
        
        self.subjects = replayedSubjects
        self.replayId = UUID()
        
        let maxDelay = Double(globalCounter) * 0.15
        let totalAnimationDuration = maxDelay + 0.4
        badgeAnimationCycle += 1
        let cycle = badgeAnimationCycle
        scheduleBadgeSettle(after: totalAnimationDuration, cycle: cycle)
        
        Task {
            try? await Task.sleep(for: .seconds(totalAnimationDuration))
            
            await MainActor.run {
                guard self.badgeAnimationCycle == cycle else { return }
                self.isReplaying = false
                checkAndShowTrophy(after: totalAnimationDuration, cycle: cycle)
            }
        }
    }
}
