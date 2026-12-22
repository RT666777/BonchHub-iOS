import SwiftUI
import UIKit

struct ScheduleEntranceTimeline: Equatable {
    let day: Date
    let startedAt: Date
    let animatedRowCount: Int

    static let maxAnimatedRows = 6

    private static let firstRowDelay: TimeInterval = 0.1
    private static let rowStagger: TimeInterval = 0.085
    private static let badgesPause: TimeInterval = 0.52
    private static let badgesSettle: TimeInterval = 0.42
    private static let badgeRevealTolerance: TimeInterval = 0.25

    static let rowSpring = Spring(response: 0.6, dampingRatio: 0.7)
    static let badgeRevealAnimation: Animation = .spring(response: 0.4, dampingFraction: 0.8)

    init(day: Date, startedAt: Date, rowCount: Int) {
        self.day = day
        self.startedAt = startedAt
        self.animatedRowCount = min(max(rowCount, 0), Self.maxAnimatedRows)
    }

    private func rowDelay(_ index: Int) -> TimeInterval {
        Self.firstRowDelay + Double(index) * Self.rowStagger
    }

    var badgesRevealOffset: TimeInterval {
        rowDelay(animatedRowCount) + Self.badgesPause
    }

    var finishOffset: TimeInterval {
        let rowsSettled = rowDelay(max(animatedRowCount - 1, 0)) + Self.rowSpring.settlingDuration
        return max(badgesRevealOffset + Self.badgesSettle, rowsSettled)
    }

    func rowProgress(index: Int, at date: Date) -> Double {
        guard index < animatedRowCount else { return 1 }
        let elapsed = date.timeIntervalSince(startedAt) - rowDelay(index)
        guard elapsed > 0 else { return 0 }
        guard elapsed < Self.rowSpring.settlingDuration else { return 1 }
        return Self.rowSpring.value(target: 1.0, time: elapsed)
    }

    func isRowMoving(index: Int, at date: Date) -> Bool {
        guard index < animatedRowCount else { return false }
        return date.timeIntervalSince(startedAt) < rowDelay(index) + Self.rowSpring.settlingDuration
    }

    func badgeRevealAnimation(renderedAt date: Date) -> Animation? {
        let lateness = date.timeIntervalSince(startedAt) - badgesRevealOffset
        return lateness < Self.badgeRevealTolerance ? Self.badgeRevealAnimation : nil
    }
}

enum ScheduleEntrancePhase: Equatable {
    case idle
    case pending(day: Date)
    case running(ScheduleEntranceTimeline, badgesShown: Bool)
    case finished

    private func concerns(_ day: Date, calendar: Calendar) -> Bool {
        switch self {
        case .pending(let entranceDay):
            return calendar.isDate(day, inSameDayAs: entranceDay)
        case .running(let timeline, _):
            return calendar.isDate(day, inSameDayAs: timeline.day)
        case .idle, .finished:
            return false
        }
    }

    func scoped(to day: Date, calendar: Calendar) -> ScheduleEntrancePhase {
        concerns(day, calendar: calendar) ? self : .idle
    }

    func rows(for day: Date, calendar: Calendar) -> ScheduleEntranceRows {
        guard concerns(day, calendar: calendar) else { return .static }
        switch self {
        case .pending: return .hidden
        case .running(let timeline, _): return .running(timeline)
        case .idle, .finished: return .static
        }
    }

    func showsBadges(for day: Date, calendar: Calendar) -> Bool {
        guard concerns(day, calendar: calendar) else { return true }
        switch self {
        case .pending: return false
        case .running(_, let badgesShown): return badgesShown
        case .idle, .finished: return true
        }
    }

    func badgeRevealAnimation(renderedAt date: Date) -> Animation? {
        guard case .running(let timeline, true) = self else { return nil }
        return timeline.badgeRevealAnimation(renderedAt: date)
    }

    var weekCards: ScheduleEntranceRows {
        switch self {
        case .pending: return .hidden
        case .running(let timeline, _): return .running(timeline)
        case .idle, .finished: return .static
        }
    }
}

enum ScheduleEntranceRows: Equatable {
    case `static`
    case hidden
    case running(ScheduleEntranceTimeline)
}

extension View {
    func scheduleEntranceReveal(_ rows: ScheduleEntranceRows, index: Int) -> some View {
        modifier(ScheduleEntranceRevealModifier(rows: rows, index: index, motion: .slide))
    }

    func scheduleEntranceFlyIn(_ rows: ScheduleEntranceRows, index: Int) -> some View {
        modifier(ScheduleEntranceRevealModifier(rows: rows, index: index, motion: .flyIn))
    }
}

private enum ScheduleEntranceMotion {
    case slide
    case flyIn
}

private struct ScheduleEntranceRevealModifier: ViewModifier {
    let rows: ScheduleEntranceRows
    let index: Int
    let motion: ScheduleEntranceMotion

    private static let flyInOffset = CGSize(width: -120, height: -160)
    private static let flyInStartScale = 0.8

    func body(content: Content) -> some View {
        TimelineView(AnimationTimelineSchedule(minimumInterval: nil, paused: !isRunning)) { context in
            let progress = progress(at: context.date)
            let remaining = 1 - progress

            switch motion {
            case .slide:
                content
                    .offset(x: -remaining * UIScreen.main.bounds.width)
                    .opacity(min(max(progress, 0), 1))
            case .flyIn:
                content
                    .offset(
                        x: remaining * Self.flyInOffset.width,
                        y: remaining * Self.flyInOffset.height
                    )
                    .scaleEffect(Self.flyInStartScale + (1 - Self.flyInStartScale) * progress)
                    .opacity(min(max(progress, 0), 1))
            }
        }
    }

    private var isRunning: Bool {
        guard case .running(let timeline) = rows else { return false }
        return timeline.isRowMoving(index: index, at: Date())
    }

    private func progress(at date: Date) -> Double {
        switch rows {
        case .static: return 1
        case .hidden: return index < ScheduleEntranceTimeline.maxAnimatedRows ? 0 : 1
        case .running(let timeline): return timeline.rowProgress(index: index, at: date)
        }
    }
}
