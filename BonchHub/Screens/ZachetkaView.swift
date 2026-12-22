import SwiftUI
import Combine

@MainActor
final class ZachetkaViewModel: ObservableObject {
    enum FetchTrigger {
        case initial
        case backgroundValidation
        case pullToRefresh

        var shouldShowBlockingLoader: Bool { self == .initial }
        var shouldSurfaceErrors: Bool { self != .backgroundValidation }
    }

    @Published var semesters: [ZachetkaSemester] = []
    @Published var averageGrade: Double?
    @Published var gradedCount = 0
    @Published var isCached = false
    @Published var updatedAt: Date?
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let userId: String
    private let service = ZachetkaService()
    private let updates = LKUpdatesStore.shared
    private var updatesCancellable: AnyCancellable?
    private let cacheNamespace = DemoModeStore.cacheNamespace
    private var cacheKey: String { "zachetka_cache_\(cacheNamespace)_\(userId)" }

    init(userId: String) {
        self.userId = userId
        loadFromCache()
        observeUpdates()
    }

    private func observeUpdates() {
        updatesCancellable = updates.changes
            .filter { $0 == .zachetka }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.load(trigger: .backgroundValidation)
                }
            }
    }

    func loadInitialData() async {
        if semesters.isEmpty {
            await load(trigger: .initial)
        } else if await updates.shouldReload(.zachetka) {
            await load(trigger: .backgroundValidation)
        }
    }

    func load(trigger: FetchTrigger = .backgroundValidation) async {
        guard !userId.isEmpty else {
            errorMessage = "Не найден user_id для загрузки зачётки."
            return
        }

        if trigger.shouldShowBlockingLoader && semesters.isEmpty {
            isLoading = true
        }

        if trigger.shouldSurfaceErrors {
            errorMessage = nil
        }

        defer { isLoading = false }

        do {
            let response = try await updates.track(.zachetka) {
                try await service.fetchZachetka(userId: userId)
            }
            apply(response)
            saveToCache(response)
        } catch {
            if trigger.shouldSurfaceErrors && semesters.isEmpty {
                errorMessage = "Не удалось загрузить зачётку: \(error.localizedDescription)"
            }
        }
    }

    private func apply(_ response: ZachetkaResponse) {
        semesters = response.semesters
        averageGrade = response.averageGrade
        gradedCount = response.gradedCount
        isCached = response.isCached
        updatedAt = Self.parseDate(response.updatedAt)
    }

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: raw) { return date }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fallback.date(from: raw)
    }

    private func loadFromCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let response = try? JSONDecoder().decode(ZachetkaResponse.self, from: data) else {
            return
        }
        apply(response)
    }

    private func saveToCache(_ response: ZachetkaResponse) {
        if let data = try? JSONEncoder().encode(response) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}

struct ZachetkaView: View {
    @StateObject private var viewModel: ZachetkaViewModel
    @StateObject private var teacherStore = TeacherDirectoryStore()
    @State private var selectedTeacherID: Int?

    init(userId: String) {
        _viewModel = StateObject(wrappedValue: ZachetkaViewModel(userId: userId))
    }

    var body: some View {
        List {
            if let errorMessage = viewModel.errorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                        Button("Повторить") {
                            Task { await viewModel.load(trigger: .initial) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if viewModel.semesters.isEmpty && !viewModel.isLoading && viewModel.errorMessage == nil {
                Section {
                    ContentUnavailableView(
                        "Зачётка пуста",
                        systemImage: "list.bullet.rectangle.portrait",
                        description: Text("Оценки появятся после того, как методист или преподаватель закроет ведомость.")
                    )
                }
            } else {
                if let average = viewModel.averageGrade {
                    Section {
                        ZachetkaAverageCard(average: average, gradedCount: viewModel.gradedCount)
                    }
                }

                ForEach(viewModel.semesters) { semester in
                    Section {
                        ForEach(semester.entries) { entry in
                            ZachetkaEntryRow(
                                entry: entry,
                                teacherStore: teacherStore,
                                onSelectTeacher: { selectedTeacherID = $0 }
                            )
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        }
                    } header: {
                        HStack {
                            Text(semester.title)
                            Spacer()
                            if let average = semester.averageGrade {
                                Text("Средний: \(Self.format(average))")
                            }
                        }
                    } footer: {
                        Text("Дисциплин: \(semester.entries.count)")
                    }
                }

                if let footer = freshnessText {
                    Section {
                        Text(footer)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .winterListBackground()
        .overlay {
            if viewModel.isLoading && viewModel.semesters.isEmpty {
                ProgressView("Загрузка зачётки...")
            }
        }
        .navigationDestination(item: $selectedTeacherID) { teacherID in
            TeacherDetailView(teacherID: teacherID)
                .environmentObject(teacherStore)
        }
        .navigationTitle("Зачётка")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await viewModel.loadInitialData()
        }
        .task {
            await teacherStore.loadTeachers()
        }
        .refreshable {
            await viewModel.load(trigger: .pullToRefresh)
        }
    }

    private var freshnessText: String? {
        guard let updatedAt = viewModel.updatedAt else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM, HH:mm"
        let prefix = viewModel.isCached ? "Данные из кэша" : "Обновлено"
        return "\(prefix): \(formatter.string(from: updatedAt))"
    }

    static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

private struct ZachetkaAverageCard: View {
    let average: Double
    let gradedCount: Int

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Средний балл")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(ZachetkaView.format(average))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(ZachetkaGradeStyle.color(forValue: Int(average.rounded())))
            }

            Spacer()

            Text("\(gradedCount) \(Self.gradeWord(for: gradedCount))")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 6)
    }

    private static func gradeWord(for count: Int) -> String {
        let remainder100 = count % 100
        let remainder10 = count % 10
        if (11...14).contains(remainder100) { return "оценок" }
        if remainder10 == 1 { return "оценка" }
        if (2...4).contains(remainder10) { return "оценки" }
        return "оценок"
    }
}

private struct ZachetkaEntryRow: View {
    let entry: ZachetkaEntry
    @ObservedObject var teacherStore: TeacherDirectoryStore
    let onSelectTeacher: (Int) -> Void

    private var linkableTeacherIDs: [Int] {
        entry.teachers.compactMap(\.teacherId).filter { teacherStore.teacher(with: $0) != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(entry.name)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)

                ZachetkaGradeBadge(entry: entry)
            }

            HStack(spacing: 8) {
                ZachetkaControlBadge(control: entry.control)

                if let hours = entry.hours {
                    Text("\(hours) ч.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let date = entry.formattedDate {
                    Text("· \(date)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !entry.teachers.isEmpty {
                ZachetkaTeachersLine(
                    teachers: entry.teachers,
                    teacherStore: teacherStore,
                    onSelectTeacher: onSelectTeacher
                )
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            if let first = linkableTeacherIDs.first {
                onSelectTeacher(first)
            }
        }
    }
}

private struct ZachetkaTeachersLine: View {
    let teachers: [ZachetkaTeacher]
    @ObservedObject var teacherStore: TeacherDirectoryStore
    let onSelectTeacher: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(teachers.enumerated()), id: \.element.id) { index, teacher in
                if index > 0 {
                    Text(",")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let teacherID = teacher.teacherId, teacherStore.teacher(with: teacherID) != nil {
                    Button {
                        onSelectTeacher(teacherID)
                    } label: {
                        Text(teacher.name)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(teacher.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ZachetkaControlBadge: View {
    let control: ZachetkaControl

    var body: some View {
        Text(control.title)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        ZachetkaGradeStyle.color(for: control)
    }
}

private struct ZachetkaGradeBadge: View {
    let entry: ZachetkaEntry

    var body: some View {
        Text(entry.isPending ? "—" : entry.grade)
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        ZachetkaGradeStyle.color(for: entry)
    }
}

private enum ZachetkaGradeStyle {
    static func color(for entry: ZachetkaEntry) -> Color {
        if entry.isPending { return .secondary }
        if let value = entry.gradeValue { return color(forValue: value) }
        return entry.grade.lowercased().hasPrefix("не") ? .red : .green
    }

    static func color(for control: ZachetkaControl) -> Color {
        switch control {
        case .exam: return .purple
        case .zachet: return .green
        case .unknown: return .secondary
        }
    }

    static func color(forValue value: Int) -> Color {
        switch value {
        case 5: return .green
        case 4: return .blue
        case 3: return .orange
        default: return .red
        }
    }
}
