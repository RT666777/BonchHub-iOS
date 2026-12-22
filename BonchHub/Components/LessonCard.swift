import SwiftUI

struct LessonCard: View {
    let lesson: Lesson
    var isNext: Bool = false
    var previousLesson: Lesson? = nil
    var availableAttendance: AvailableLessonResponse? = nil
    var attendanceMark: AttendanceMarkEntry? = nil
    var hasNote: Bool = false
    var isAutomarkSkipped: Bool = false
    var taskBadge: LessonTaskBadge? = nil
    var courseStanding: SubjectCourseStanding? = nil
    var showsDynamicBadges: Bool = true
    var badgeRevealAnimation: Animation? = .spring(response: 0.4, dampingFraction: 0.8)
    var animatesProgress: Bool = true

    var body: some View {
        TimelineView(
            LessonProgressSchedule(
                lesson: lesson.progressInterval,
                previousLesson: previousLesson?.progressInterval
            )
        ) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        let calendar = Calendar.currentRu
        let phase = lesson.progressInterval.flatMap {
            LessonProgress.phase(of: $0, now: now, calendar: calendar)
        }
        let followsOngoingLesson = previousLesson?.progressInterval.flatMap {
            LessonProgress.phase(of: $0, now: now, calendar: calendar)
        }?.isOngoing == true

        let displayedAvailableAttendance = showsDynamicBadges ? availableAttendance : nil
        let displayedAttendanceMark = showsDynamicBadges ? attendanceMark : nil
        let displayedIsNext = showsDynamicBadges && isNext
        let displayedHasNote = showsDynamicBadges && hasNote
        let displayedIsSkipped = showsDynamicBadges && isAutomarkSkipped && attendanceMark == nil
        let displayedMinutesLeft = showsDynamicBadges ? phase?.minutesLeft : nil
        let highlightsNext = displayedIsNext && !followsOngoingLesson
        let isDimmed = phase == .finished && availableAttendance == nil
        let progressAnimation: Animation? = animatesProgress ? .easeInOut(duration: 0.35) : nil

        return HStack(alignment: .top, spacing: 10) {

            if !lesson.startTime.isEmpty || !lesson.number.isEmpty {
                VStack(spacing: 0) {
                    if !lesson.number.isEmpty {
                        Text("\(lesson.number)")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(lesson.type.color))
                            .padding(.bottom, 6)
                    } else {
                    }

                    if !lesson.startTime.isEmpty {
                        Text(lesson.startTime)
                            .font(.headline)

                        LessonTimeScale(
                            color: lesson.type.color,
                            filledFraction: phase?.filledFraction ?? 1
                        )
                        .frame(width: 4)
                        .padding(.vertical, 4)

                        Text(lesson.endTime)
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                }
                .frame(width: 60)
            }

            VStack(alignment: .leading, spacing: 5) {
                if displayedAvailableAttendance != nil {
                    attendanceLabel(minutesLeft: displayedMinutesLeft)
                        .padding(.bottom, 2)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.9)),
                            removal: .opacity.combined(with: .scale(scale: 0.8))
                        ))
                } else if let minutesLeft = displayedMinutesLeft {
                    Text("Осталось \(LessonProgress.shortText(minutesLeft: minutesLeft))")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(lesson.type.color)
                        .contentTransition(.numericText(countsDown: true))
                        .padding(.bottom, 2)
                        .accessibilityLabel("До конца пары \(LessonProgress.spokenText(minutesLeft: minutesLeft))")
                } else if displayedIsNext {
                    Text("Следующая пара")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(highlightsNext ? .accentColor : .secondary)
                        .padding(.bottom, 2)
                }

                Text(lesson.subject)
                    .font(.title3)
                    .fontWeight(.bold)
                    .lineLimit(2)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Image(systemName: "person.fill")
                                .font(.caption)
                            Text(lesson.professor)
                                .font(.subheadline)
                                .lineLimit(1)
                        }

                        HStack {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.caption)
                            Text(lesson.room.formattedRoom)
                                .font(.subheadline)
                        }
                    }
                    .foregroundColor(.secondary)

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: 6) {
                            if displayedIsSkipped {
                                Image(systemName: "figure.walk.departure")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                                    .accessibilityLabel("Не пойду, автопосещение пропустит эту пару")
                            }

                            HStack(spacing: 4) {
                                Text(lesson.type.rawValue)

                                if let courseStanding {
                                    Text(courseStanding.shortText)
                                        .fontWeight(.semibold)
                                        .monospacedDigit()
                                }
                            }
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .background(lesson.type.color.opacity(0.2))
                                .foregroundColor(lesson.type.color)
                                .cornerRadius(5)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(courseStanding?.spokenText ?? lesson.type.rawValue)
                        }

                        if let taskBadge, taskBadge.open > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "checklist")
                                Text("\(taskBadge.open)")
                                    .monospacedDigit()
                                if taskBadge.hasShared {
                                    Image(systemName: "person.2.fill")
                                }
                            }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(taskBadge.hasOverdue ? Color.red : Color.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .background((taskBadge.hasOverdue ? Color.red : Color.secondary).opacity(0.14))
                                .cornerRadius(5)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Self.taskBadgeLabel(taskBadge))
                        }

                        if let attendanceMark = displayedAttendanceMark {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark.circle.fill")
                                Text(attendanceTitle(for: attendanceMark))
                            }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(attendanceColor(for: attendanceMark))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .background(attendanceColor(for: attendanceMark).opacity(0.14))
                                .cornerRadius(5)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .background(
            cardBackground(
                offersAttendance: displayedAvailableAttendance != nil,
                isOngoing: displayedMinutesLeft != nil,
                highlightsNext: highlightsNext
            )
        )
        .cornerRadius(12)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .animation(badgeRevealAnimation, value: showsDynamicBadges)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: displayedAvailableAttendance != nil)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: displayedIsNext)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: displayedAttendanceMark != nil)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: taskBadge)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: displayedIsSkipped)
        .animation(progressAnimation, value: phase)
        .animation(progressAnimation, value: highlightsNext)
        .overlay(alignment: .topTrailing) {
            if displayedHasNote {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                    .offset(x: -8, y: 8)
            }
        }
        .opacity(isDimmed ? 0.5 : 1)
        .animation(progressAnimation, value: isDimmed)
    }

    private static func taskBadgeLabel(_ badge: LessonTaskBadge) -> String {
        let count = badge.open
        let mod10 = count % 10, mod100 = count % 100
        let word: String
        if mod10 == 1 && mod100 != 11 { word = "задача" }
        else if (2...4).contains(mod10) && !(12...14).contains(mod100) { word = "задачи" }
        else { word = "задач" }
        return "\(count) \(word) к паре"
            + (badge.hasShared ? ", есть задание от старосты" : "")
            + (badge.hasOverdue ? ", есть просроченная" : "")
    }

    private func attendanceLabel(minutesLeft: Int?) -> some View {
        HStack(spacing: 0) {
            Text("Можно отметиться")
                .foregroundColor(.orange)

            if let minutesLeft {
                Text(" · \(LessonProgress.shortText(minutesLeft: minutesLeft))")
                    .foregroundColor(.secondary)
                    .contentTransition(.numericText(countsDown: true))
            }
        }
        .font(.caption)
        .fontWeight(.bold)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            minutesLeft.map { "Можно отметиться, до конца пары \(LessonProgress.spokenText(minutesLeft: $0))" }
                ?? "Можно отметиться"
        )
    }

    private func cardBackground(offersAttendance: Bool, isOngoing: Bool, highlightsNext: Bool) -> Color {
        if offersAttendance { return Color.orange.opacity(0.1) }
        if isOngoing { return lesson.type.color.opacity(0.1) }
        if highlightsNext { return Color.accentColor.opacity(0.1) }
        return .clear
    }

    private func attendanceTitle(for mark: AttendanceMarkEntry) -> String {
        mark.isAutomatic ? "Автоотметка" : "Отмечено"
    }

    private func attendanceColor(for mark: AttendanceMarkEntry) -> Color {
        mark.isAutomatic ? .teal : .green
    }
}

private extension Lesson {
    var progressInterval: DateInterval? {
        guard let start = fullStartDate, let end = fullEndDate, end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}

struct LessonTimeScale: View {
    let color: Color
    let filledFraction: Double

    var body: some View {
        Rectangle()
            .fill(color.opacity(0.25))
            .overlay {
                TopFill(fraction: filledFraction)
                    .fill(color)
            }
            .accessibilityHidden(true)
    }
}

nonisolated private struct TopFill: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(fraction, 0), 1)
        return Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * clamped))
    }
}

nonisolated struct LessonProgressSchedule: TimelineSchedule {
    let lesson: DateInterval?
    let previousLesson: DateInterval?

    func entries(from startDate: Date, mode: Mode) -> [Date] {
        let own = lesson.map {
            LessonProgress.refreshDates(of: $0, after: startDate, calendar: .currentRu)
        } ?? []
        let previous = [previousLesson?.start, previousLesson?.end]
            .compactMap { $0 }
            .filter { $0 > startDate }

        return [startDate] + Set(own + previous).sorted()
    }
}
