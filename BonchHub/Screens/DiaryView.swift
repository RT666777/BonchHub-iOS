import SwiftUI

enum BadgeType {
    case grade, absence
}

struct DiaryBadgeItem: Identifiable, Equatable {
    let id: String
    let mark: String
    let type: BadgeType
    let isNew: Bool
    let newIndex: Int?
    let date: String
    let cellID: String

    func with(isNew: Bool, newIndex: Int?) -> DiaryBadgeItem {
        DiaryBadgeItem(id: id, mark: mark, type: type, isNew: isNew, newIndex: newIndex, date: date, cellID: cellID)
    }

    static func marks(inCell text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

struct DiaryBadgeCell: Identifiable {
    var id: String { badges[0].cellID }
    let badges: [DiaryBadgeItem]
    var date: String { badges[0].date }
    var isGroup: Bool { badges.count > 1 }

    static func group(_ badges: [DiaryBadgeItem]) -> [DiaryBadgeCell] {
        var cells: [DiaryBadgeCell] = []
        var current: [DiaryBadgeItem] = []
        for badge in badges {
            if let last = current.last, last.cellID != badge.cellID {
                cells.append(DiaryBadgeCell(badges: current))
                current = []
            }
            current.append(badge)
        }
        if !current.isEmpty { cells.append(DiaryBadgeCell(badges: current)) }
        return cells
    }
}

struct DiarySubject: Identifiable, Equatable {
    var id: String { name }
    let name: String
    var badges: [DiaryBadgeItem]
    
    var absences: Int { badges.filter { $0.type == .absence }.count }
    var grades: [String] { badges.filter { $0.type == .grade }.map { $0.mark } }
    var cells: [DiaryBadgeCell] { DiaryBadgeCell.group(badges) }
    var summary: DiaryGradeSummary { DiaryGradeSummary(badges: badges) }
}

struct DiaryView: View {
    @StateObject private var viewModel: DiaryViewModel
    @AppStorage("lastUserId") private var lastUserId: String = ""
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false
    
    init() {
        let savedUserId = UserDefaults.standard.string(forKey: "lastUserId") ?? ""
        _viewModel = StateObject(wrappedValue: DiaryViewModel(userId: savedUserId))
    }
    
    var body: some View {
        ZStack {
            List {
                let overall = DiaryGradeSummary(badges: viewModel.subjects.flatMap(\.badges))
                if overall.average != nil {
                    Section {
                        DiaryAverageCard(summary: overall)
                    }
                }

                Section {
                    ForEach(viewModel.subjects) { subject in
                        NavigationLink(destination: SubjectDetailView(subject: subject)) {
                            DiarySubjectRow(subject: subject, replayId: viewModel.replayId)
                        }
                    }
                }
            }
            .winterListBackground()
            .listStyle(InsetGroupedListStyle())
            
            if viewModel.isLoading && viewModel.subjects.isEmpty {
                ProgressView("Загрузка оценок...")
                    .transition(.opacity)
                    .zIndex(2)
            }
            
            if !viewModel.isLoading && viewModel.subjects.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text("Пока нет оценок")
                        .foregroundColor(.secondary)
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: viewModel.isLoading)
        .navigationTitle("Дневник")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup {
                if viewModel.showTrophy {
                    if !viewModel.subjects.isEmpty {
                        Button(action: {
                            viewModel.triggerReplayAll()
                        }) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundColor(viewModel.isReplaying ? .secondary : .accentColor)
                                .rotationEffect(.degrees(viewModel.isReplaying ? 360 : 0))
                                .animation(
                                    viewModel.isReplaying ? .linear(duration: 1).repeatForever(autoreverses: false) : .default,
                                    value: viewModel.isReplaying
                                )
                        }
                        .disabled(viewModel.isReplaying)
                    }
                    
                    NavigationLink(destination: LeaderboardView()) {
                        Image(systemName: "trophy")
                            .foregroundColor(.accentColor)
                    }
                }
            }
        }
        .task(id: "\(lastUserId)-\(isDemoMode)") {
            viewModel.updateUserId(lastUserId)
            
            let hasCachedData = !viewModel.subjects.isEmpty
            guard await viewModel.shouldLoadOnAppear() else {
                LeaderboardCache.prewarmCache()
                return
            }
            await viewModel.fetchDiary(trigger: hasCachedData ? .background : .initial)
        }
        .refreshable {
            await viewModel.fetchDiary(trigger: .pullToRefresh)
        }
    }
}

struct DiarySubjectRow: View {
    let subject: DiarySubject
    let replayId: UUID
    @State private var isVisible = false
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(subject.name)
                    .font(.headline)
                    .foregroundColor(.primary)
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if subject.badges.isEmpty {
                            Text("Нет данных")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        
                        ForEach(subject.cells) { cell in
                            DiaryBadgeCellView(cell: cell) { badge in
                                DiaryBadgeView(
                                    badge: badge,
                                    isVisible: isVisible
                                )
                                .id("\(badge.id)_\(replayId)")
                            }
                        }
                    }
                }
                .scrollClipDisabled()
            }
            Spacer(minLength: 8)
            if let average = subject.summary.average {
                DiarySubjectAverageBadge(average: average)
            }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }
}

struct DiaryBadgeCellView<Mark: View>: View {
    let cell: DiaryBadgeCell
    var spacing: CGFloat = 3
    @ViewBuilder let mark: (DiaryBadgeItem) -> Mark

    private static var inset: CGFloat { 6 }

    var body: some View {
        if cell.isGroup {
            HStack(spacing: spacing) {
                ForEach(cell.badges) { mark($0) }
            }
            .padding(.horizontal, Self.inset)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color(.tertiarySystemFill)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("За одну пару: \(cell.badges.map(\.mark).joined(separator: " и "))")
        } else {
            mark(cell.badges[0])
        }
    }
}

struct DiaryBadgeView: View {
    let badge: DiaryBadgeItem
    let isVisible: Bool
    
    let overshootScale: CGFloat = 1.8
    let scaleUpDuration: Double = 0.2
    let scaleDownDuration: Double = 0.2
    
    @State private var currentScale: CGFloat = 1.0
    @State private var currentOpacity: Double = 1.0
    @State private var hasAnimatedLocally = false
    @State private var animationTask: Task<Void, Never>?
    
    init(badge: DiaryBadgeItem, isVisible: Bool) {
        self.badge = badge
        self.isVisible = isVisible
        
        _currentScale = State(initialValue: badge.isNew ? 0.01 : 1.0)
        _currentOpacity = State(initialValue: badge.isNew ? 0.0 : 1.0)
    }
    
    private var badgeColors: (background: Color, text: Color) {
        switch badge.mark {
        case "5": return (.clear, .green)
        case "4": return (.clear, .blue)
        case "3": return (.clear, .orange)
        case "2": return (.clear, .red)
        case "Н", "н": return (.clear, .gray)
        default: return (.clear, .primary)
        }
    }
    
    var body: some View {
        Text(badge.mark)
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .foregroundColor(badgeColors.text)
            .background(badgeColors.background)
            .scaleEffect(currentScale)
            .opacity(currentOpacity)
            .onChange(of: isVisible) { oldValue, newValue in
                if newValue && badge.isNew {
                    startAnimationIfNeeded()
                }
            }
            .onChange(of: badge.isNew) { _, _ in
                syncPresentationState()
                if isVisible {
                    startAnimationIfNeeded()
                }
            }
            .onAppear {
                syncPresentationState()
                if isVisible { startAnimationIfNeeded() }
            }
            .onDisappear {
                animationTask?.cancel()
            }
    }
    
    private func syncPresentationState() {
        if badge.isNew {
            guard !hasAnimatedLocally else { return }
            currentScale = 0.01
            currentOpacity = 0.0
        } else {
            animationTask?.cancel()
            hasAnimatedLocally = true
            currentScale = 1.0
            currentOpacity = 1.0
        }
    }
    
    private func startAnimationIfNeeded() {
        guard !hasAnimatedLocally, let newIndex = badge.newIndex else { return }
        hasAnimatedLocally = true
        let delay = Double(newIndex) * 0.15
        
        animationTask?.cancel()
        animationTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: scaleUpDuration)) {
                    currentOpacity = 1.0
                    currentScale = overshootScale
                } completion: {
                    withAnimation(.easeInOut(duration: scaleDownDuration)) {
                        currentScale = 1.0
                    }
                }
            }
        }
    }
}
