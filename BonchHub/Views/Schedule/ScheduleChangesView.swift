import SwiftUI

struct ScheduleChangesView: View {
    let groupId: String?

    @Environment(\.dismiss) var dismiss
    @State private var rawItems: [ScheduleChangeItem] = []
    @State private var groupedChanges: [(String, [ResolvedScheduleChange])] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let service = ScheduleService()

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack {
                        Spacer()
                        ProgressView()
                            .scaleEffect(1.2)
                        Spacer()
                    }
                } else if let error = errorMessage {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(error)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                        Button("Повторить") {
                            Task { await loadChangesWithCache() }
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                    }
                } else if groupedChanges.isEmpty {
                    emptyStateView
                } else {
                    changesListView
                }
            }
            .winterBackground()
            .navigationTitle("Изменения расписания")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.close) {
                    dismiss()
                }
            }
        }
        .task { await loadChangesWithCache() }
    }

    private var emptyStateView: some View {
        ScrollView {

            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 44))
                    .foregroundStyle(.green.opacity(0.7))

                Text("Изменений не обнаружено")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text("При следующих изменениях расписания они появятся здесь")
                    .multilineTextAlignment(.center)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)
            }
            .padding(.top, 60)
        }
    }

    private var changesListView: some View {
        ScrollView {

            LazyVStack(spacing: 24) {
                ForEach(groupedChanges, id: \.0) { dateKey, items in
                    ChangeSectionView(dateKey: dateKey, items: items)
                }
            }
            .padding(.vertical)
        }
    }

    private func rebuildGroupedChanges(from items: [ScheduleChangeItem]) {
        let resolved = ScheduleChangeReconciler.resolve(items)
        let grouped = Dictionary(grouping: resolved) { Self.sectionKey(for: $0) }
        groupedChanges = grouped
            .mapValues { $0.sorted(by: Self.withinSection) }
            .sorted { $0.key < $1.key }
    }

    private static func sectionKey(for change: ResolvedScheduleChange) -> String {
        if let date = change.lessonDate {
            return keyFormatter.string(from: date)
        }
        return String(change.detectedAt.prefix(10))
    }

    private nonisolated static func withinSection(_ lhs: ResolvedScheduleChange, _ rhs: ResolvedScheduleChange) -> Bool {
        lhs.pairNumber.localizedStandardCompare(rhs.pairNumber) == .orderedAscending
    }

    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func loadChangesWithCache() async {
        guard let groupIdStr = groupId, let groupIdInt = Int(groupIdStr) else {
            isLoading = false
            return
        }

        if let cached = ScheduleChangesCache.load(forGroup: groupIdInt) {
            rawItems = cached
            rebuildGroupedChanges(from: cached)
            isLoading = false
        }

        do {
            let freshData = try await service.fetchScheduleChanges(groupId: groupIdInt)

            if freshData != rawItems {
                withAnimation(.easeInOut(duration: 0.3)) {
                    rawItems = freshData
                    rebuildGroupedChanges(from: freshData)
                }
                ScheduleChangesCache.save(items: freshData, forGroup: groupIdInt)
            }
        } catch {
            if rawItems.isEmpty {
                errorMessage = "Не удалось загрузить изменения"
            }
        }

        isLoading = false
    }
}

private struct ChangeSectionView: View, Equatable {
    let dateKey: String
    let items: [ResolvedScheduleChange]

    private static let inputFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let outputFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEE, d MMMM"
        return f
    }()

    static func == (lhs: ChangeSectionView, rhs: ChangeSectionView) -> Bool {
        lhs.dateKey == rhs.dateKey && lhs.items == rhs.items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(formatSectionDate(dateKey))
                .font(.headline)
                .foregroundStyle(.primary)
                .padding(.horizontal)

            VStack(spacing: 12) {
                ForEach(items) { item in
                    ChangeCardView(item: item)
                }
            }
        }
    }

    private func formatSectionDate(_ dateKey: String) -> String {
        guard let date = Self.inputFormatter.date(from: dateKey) else {
            return dateKey
        }

        if Calendar.current.isDateInToday(date) {
            return "Сегодня"
        } else if Calendar.current.isDateInTomorrow(date) {
            return "Завтра"
        } else if Calendar.current.isDateInYesterday(date) {
            return "Вчера"
        }

        return Self.outputFormatter.string(from: date).capitalizedFirst
    }
}

private struct ChangeCardView: View, Equatable {
    let item: ResolvedScheduleChange

    static func == (lhs: ChangeCardView, rhs: ChangeCardView) -> Bool {
        lhs.item == rhs.item
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            typeBadge
            subjectView
            if item.kind == .moved {
                moveTransition
            } else {
                whenLine
            }
            detailView
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        )
        .padding(.horizontal)
    }

    private var typeBadge: some View {
        HStack(spacing: 5) {
            Image(systemName: symbolName)
                .font(.caption)
                .fontWeight(.semibold)
            Text(typeLabel)
                .font(.caption)
                .fontWeight(.semibold)
        }
        .foregroundStyle(accent)
    }

    private var typeLabel: String {
        switch item.kind {
        case .added:    return "Новая пара"
        case .removed:  return "Пара отменена"
        case .modified: return item.subjectChanged ? "Замена пары" : "Изменение"
        case .moved:    return "Перенос пары"
        }
    }

    private var symbolName: String {
        switch item.kind {
        case .added:    return "calendar.badge.plus"
        case .removed:  return "calendar.badge.minus"
        case .modified: return item.subjectChanged ? "arrow.left.arrow.right" : "pencil"
        case .moved:    return "arrow.turn.down.right"
        }
    }

    private var accent: Color {
        switch item.kind {
        case .added:    return .green
        case .removed:  return .red
        case .modified: return .orange
        case .moved:    return .blue
        }
    }

    @ViewBuilder
    private var subjectView: some View {
        if let subjectDiff = item.diffs.first(where: { $0.field == .subject }) {
            diffText(old: subjectDiff.old, new: subjectDiff.new)
                .font(.headline)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(displaySubject)
                .font(.headline)
                .strikethrough(item.kind == .removed)
                .foregroundStyle(item.kind == .removed ? .secondary : .primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var displaySubject: String {
        item.primary.subject?.nilIfBlank ?? "Неизвестный предмет"
    }

    private var whenLine: some View {
        Label(whenText, systemImage: "clock")
            .labelStyle(.titleAndIcon)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var whenText: String {
        var parts = ["Пара \(item.pairNumber)"]
        if !item.timeStart.isEmpty { parts.append(item.timeStart) }
        return parts.joined(separator: " · ")
    }

    private static let shortDayNames = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    @ViewBuilder
    private var moveTransition: some View {
        if let origin = item.origin {
            let crossDay = origin.dayIndex != item.dayIndex
            (
                Text(slotLabel(dayIndex: origin.dayIndex, pair: origin.pairNumber,
                               time: origin.timeStart, withDay: crossDay))
                    .strikethrough()
                    .foregroundColor(.secondary)
                + Text("  →  ").foregroundColor(.secondary)
                + Text(slotLabel(dayIndex: item.dayIndex, pair: item.pairNumber,
                                 time: item.timeStart, withDay: crossDay))
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
            )
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func slotLabel(dayIndex: Int, pair: String, time: String, withDay: Bool) -> String {
        var parts: [String] = []
        if withDay, dayIndex >= 0, dayIndex < Self.shortDayNames.count {
            parts.append(Self.shortDayNames[dayIndex])
        }
        parts.append("Пара \(pair)")
        if !time.isEmpty { parts.append(time) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var detailView: some View {
        switch item.kind {
        case .modified, .moved:
            let fieldDiffs = item.diffs.filter { $0.field != .subject }
            if !fieldDiffs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(fieldDiffs) { diff in
                        DiffFieldRow(label: diff.label, old: diff.old, new: diff.new)
                    }
                }
                .padding(.top, 2)
            } else if item.kind == .moved {
                snapshotLine(item.new, strikethrough: false)
            }
        case .added:
            snapshotLine(item.new, strikethrough: false)
        case .removed:
            snapshotLine(item.old, strikethrough: true)
        }
    }

    @ViewBuilder
    private func snapshotLine(_ snapshot: LessonSnapshot, strikethrough: Bool) -> some View {
        let parts = [snapshot.teacher, snapshot.room, snapshot.type].compactMap { $0?.nilIfBlank }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .strikethrough(strikethrough)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func diffText(old: String?, new: String?) -> Text {
        Text(old?.nilIfBlank ?? "—")
            .strikethrough()
            .foregroundColor(.secondary)
        + Text("  →  ").foregroundColor(.secondary)
        + Text(new?.nilIfBlank ?? "—")
            .fontWeight(.semibold)
            .foregroundColor(.primary)
    }
}

private struct DiffFieldRow: View, Equatable {
    let label: String
    let old: String?
    let new: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            (
                Text(old?.nilIfBlank ?? "—")
                    .strikethrough()
                    .foregroundColor(.secondary)
                + Text("  →  ").foregroundColor(.secondary)
                + Text(new?.nilIfBlank ?? "—")
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
            )
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var capitalizedFirst: String {
        guard let first = first else { return self }
        return first.uppercased() + dropFirst()
    }
}
