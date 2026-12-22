import SwiftUI

enum ComparisonRowMetrics {
    static let barWidth: CGFloat = 4
    static let barSpacing: CGFloat = 12
    static let headerGap: CGFloat = 6
    static let entryPadding: CGFloat = 6
}

struct ComparisonSlotHeader: View {
    let slot: ComparisonDaySlots.Slot
    let lesson: Lesson?
    var offersAttendance = false
    var isNext = false

    var body: some View {
        TimelineView(LessonProgressSchedule(lesson: lesson.flatMap(\.comparisonInterval), previousLesson: nil)) { context in
            ComparisonHeaderLabel(title: title, status: status(now: context.date))
        }
    }

    private var title: String {
        let time = slot.interval.map { ComparisonDayText.range($0) } ?? lesson?.time ?? ""
        guard !slot.number.isEmpty else { return time }
        return time.isEmpty ? "\(slot.number) пара" : "\(slot.number) пара · \(time)"
    }

    private func status(now: Date) -> ComparisonHeaderLabel.Status? {
        guard let lesson else { return nil }
        let phase = lesson.comparisonInterval.flatMap { LessonProgress.phase(of: $0, now: now, calendar: .currentRu) }
        if offersAttendance {
            return .init(text: "Можно отметиться", color: .orange)
        }
        if let minutes = phase?.minutesLeft {
            return .init(text: "Ещё \(LessonProgress.shortText(minutesLeft: minutes))", color: lesson.type.color)
        }
        if isNext, phase != .finished {
            return .init(text: "Следующая", color: .accentColor)
        }
        return nil
    }
}

struct ComparisonHeaderLabel: View {
    struct Status {
        let text: String
        let color: Color
    }

    let title: String
    var status: Status?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(Color(.secondaryLabel))
            Spacer(minLength: 8)
            if let status {
                Text(status.text)
                    .fontWeight(.semibold)
                    .foregroundStyle(status.color)
                    .contentTransition(.numericText(countsDown: true))
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .lineLimit(1)
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct ComparisonOwnLessonRow: View {
    let lesson: Lesson
    let slotInterval: DateInterval?
    var courseStanding: SubjectCourseStanding?
    var attendanceMark: AttendanceMarkEntry?
    var offersAttendance = false
    var taskBadge: LessonTaskBadge?
    var hasNote = false
    var isAutomarkSkipped = false
    var joint: [(name: String, color: Color)] = []
    var animatesProgress = true

    var body: some View {
        TimelineView(LessonProgressSchedule(lesson: lesson.comparisonInterval, previousLesson: nil)) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        let phase = lesson.comparisonInterval.flatMap { LessonProgress.phase(of: $0, now: now, calendar: .currentRu) }
        let isDimmed = phase == .finished && !offersAttendance

        return ComparisonBarRow {
            VStack(spacing: 0) {
                LessonTimeScale(color: lesson.type.color, filledFraction: phase?.filledFraction ?? 1)
                    .animation(animatesProgress ? .easeInOut(duration: 0.35) : nil, value: phase)
                ForEach(Array(joint.enumerated()), id: \.offset) { _, group in
                    Rectangle().fill(group.color)
                }
            }
            .clipShape(Capsule())
        } content: {
            Text(lesson.subject)
                .font(.callout.weight(.semibold))
                .lineLimit(2)

            if !joint.isEmpty {
                Text("Вместе с \(ComparisonTimeline.joined(joint.map(\.name)))")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if !marks.isEmpty {
                marksText
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .opacity(isDimmed ? 0.5 : 1)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let interval = lesson.comparisonInterval, interval != slotInterval {
            parts.append(ComparisonDayText.range(interval))
        }
        parts.append(Self.professors(lesson.professor))
        let room = lesson.room.formattedRoom
        if !room.isEmpty { parts.append(room) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func professors(_ text: String) -> String {
        let names = text.components(separatedBy: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard names.count > 1 else { return names.first ?? "" }
        return "\(names[0]) и ещё \(names.count - 1)"
    }

    private var marksText: Text {
        let base = Text(marks.joined(separator: " · "))
        guard isAutomarkSkipped, attendanceMark == nil else { return base }
        return base + Text("  ") + Text(Image(systemName: "figure.walk.departure")).font(.caption2).foregroundStyle(.orange)
    }

    private var marks: [String] {
        var parts: [String] = []
        parts.append([lesson.type.rawValue, courseStanding?.shortText].compactMap { $0 }.joined(separator: " "))
        if let attendanceMark {
            parts.append(attendanceMark.isAutomatic ? "Автоотметка" : "Отмечено")
        }
        if let taskBadge, taskBadge.open > 0 {
            parts.append("Задачи: \(taskBadge.open)" + (taskBadge.hasShared ? ", от старосты" : ""))
        }
        if hasNote {
            parts.append("Заметка")
        }
        return parts
    }
}

struct ComparisonGroupPairRow: View {
    let pair: ComparisonTimeline.Pair
    let groupName: String
    let color: Color
    let slotInterval: DateInterval?

    var body: some View {
        ComparisonBarRow {
            Capsule().fill(color)
        } content: {
            Text(ComparisonTimeline.cleanSubject(pair.subject))
                .font(.callout.weight(.semibold))
                .lineLimit(2)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let interval = pair.interval, interval != slotInterval {
            parts.append(ComparisonDayText.range(interval))
        }
        parts.append(groupName)
        if !pair.room.isEmpty { parts.append(pair.room) }
        return parts.joined(separator: " · ")
    }
}

struct ComparisonNoteRow: View {
    let title: String
    var subtitle: String?
    var isPlaceholder = false
    var isEmphasized = false

    var body: some View {
        ComparisonBarRow {
            ComparisonFreeScale()
        } content: {
            Text(title)
                .font(.callout)
                .foregroundStyle(isEmphasized ? .primary : .secondary)
                .redacted(reason: isPlaceholder ? .placeholder : [])

            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ComparisonBarRow<Bar: View, Content: View>: View {
    @ViewBuilder let bar: () -> Bar
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: ComparisonRowMetrics.barSpacing) {
            bar()
                .frame(width: ComparisonRowMetrics.barWidth)
                .frame(maxHeight: .infinity)
            .padding(.vertical, 2)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    static var textLeading: CGFloat {
        ComparisonRowMetrics.barWidth + ComparisonRowMetrics.barSpacing
    }
}

enum ComparisonDayText {
    static func range(_ interval: DateInterval) -> String {
        "\(CommonFreeTime.clock(interval.start, calendar: .currentRu))–\(CommonFreeTime.clock(interval.end, calendar: .currentRu))"
    }
}

extension Lesson {
    var comparisonInterval: DateInterval? {
        guard let start = fullStartDate, let end = fullEndDate, end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}

enum ComparisonCommonStyle {
    static let fill = Color.green.opacity(0.14)
    static let title = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? .systemGreen
            : UIColor(red: 0.12, green: 0.48, blue: 0.21, alpha: 1)
    })
    static let detail = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.secondaryLabel
            : UIColor(red: 0.24, green: 0.42, blue: 0.28, alpha: 1)
    })
}

struct ComparisonCommonBand: View {
    let window: DateInterval

    var body: some View {
        TimelineView(LessonProgressSchedule(lesson: window, previousLesson: nil)) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        VStack(alignment: .leading, spacing: ComparisonRowMetrics.headerGap + ComparisonRowMetrics.entryPadding) {
            Label("Перерыв · \(ComparisonDayText.range(window))", systemImage: "cup.and.saucer.fill")
                .labelStyle(ComparisonHeaderIconLabelStyle())
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ComparisonCommonStyle.title)
                .monospacedDigit()

            ComparisonBarRow {
                Capsule().fill(Color.green)
            } content: {
                Text("Все свободны")
                    .font(.callout.weight(.semibold))
                Text(detail(now: now))
                    .font(.subheadline)
                    .foregroundStyle(ComparisonCommonStyle.detail)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(now: Date) -> String {
        if let minutes = LessonProgress.phase(of: window, now: now, calendar: .currentRu)?.minutesLeft {
            return "Ещё \(LessonProgress.shortText(minutesLeft: minutes))"
        }
        return LessonProgress.shortText(minutesLeft: Int((window.duration / 60).rounded()))
    }
}

struct ComparisonTogetherHomeBand: View {
    let at: Date
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: ComparisonRowMetrics.headerGap + ComparisonRowMetrics.entryPadding) {
            Label("Конец дня · \(CommonFreeTime.clock(at, calendar: .currentRu))", systemImage: "house.fill")
                .labelStyle(ComparisonHeaderIconLabelStyle())
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ComparisonCommonStyle.title)
                .monospacedDigit()

            ComparisonBarRow {
                Capsule().fill(Color.green)
            } content: {
                Text("Домой вместе")
                    .font(.callout.weight(.semibold))
                Text(ComparisonTimeline.joined(names))
                    .font(.subheadline)
                    .foregroundStyle(ComparisonCommonStyle.detail)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ComparisonHeaderIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon
                .imageScale(.small)
            configuration.title
        }
    }
}

struct ComparisonHomeRow: View {
    let at: Date
    let groups: [(name: String, color: Color)]

    var body: some View {
        ComparisonBarRow {
            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    Rectangle().fill(group.color)
                }
            }
            .clipShape(Capsule())
            .mask(LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom))
        } content: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "house.fill")
                    .imageScale(.small)
                    .foregroundStyle(groups.count == 1 ? groups[0].color : Color.primary)
                Text("Домой в \(CommonFreeTime.clock(at, calendar: .currentRu))")
                    .monospacedDigit()
            }
            .font(.callout.weight(.semibold))

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        let names = ComparisonTimeline.joined(groups.map(\.name))
        return groups.count > 1 ? "\(names) · вместе" : "\(names) · пары закончились"
    }
}
