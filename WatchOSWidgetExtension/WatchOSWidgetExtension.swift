import WidgetKit
import SwiftUI

struct WatchProvider: TimelineProvider {
    let manager = WatchScheduleManager()
    private let calendar = Calendar.currentRu
    
    func placeholder(in context: Context) -> WatchEntry {
        WatchEntry(date: Date(), lesson: nil, groupName: "ИСТ-2522")
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> ()) {
        let entry = WatchEntry(
            date: Date(),
            lesson: manager.getNextLesson(),
            groupName: manager.selectedGroup?.group_name
        )
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> ()) {
        let currentDate = Date()
        let entries = makeEntries(from: currentDate)
        let reloadDate = entries.last.flatMap {
            calendar.date(byAdding: .minute, value: 30, to: $0.date)
        } ?? calendar.date(byAdding: .minute, value: 30, to: currentDate) ?? currentDate.addingTimeInterval(1800)
        let timeline = Timeline(entries: entries, policy: .after(reloadDate))
        completion(timeline)
    }

    private func makeEntries(from currentDate: Date) -> [WatchEntry] {
        let groupName = manager.selectedGroup?.group_name
        let lessons = manager.lessonsAround(date: currentDate)

        var checkpoints = Set([currentDate])
        checkpoints.insert(calendar.date(byAdding: .minute, value: 15, to: currentDate) ?? currentDate.addingTimeInterval(900))

        for lesson in lessons {
            if let start = lesson.fullStartDate, start > currentDate {
                checkpoints.insert(start)
            }

            if let end = lesson.fullEndDate, end > currentDate {
                checkpoints.insert(end)
            }
        }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: currentDate),
           let midnight = calendar.date(bySettingHour: 0, minute: 1, second: 0, of: tomorrow) {
            checkpoints.insert(midnight)
        }

        return checkpoints
            .sorted()
            .map { date in
                WatchEntry(date: date, lesson: manager.getNextLesson(at: date), groupName: groupName)
            }
    }
}

struct WatchEntry: TimelineEntry {
    let date: Date
    let lesson: Lesson?
    let groupName: String?
}

struct WatchWidgetEntryView: View {
    var entry: WatchProvider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            if let lesson = entry.lesson {
                switch family {
                case .accessoryRectangular:
                    WatchRectangularLayout(lesson: lesson, referenceDate: entry.date)
                case .accessoryCircular:
                    WatchCircularLayout(lesson: lesson, referenceDate: entry.date)
                case .accessoryInline:
                    WatchInlineLayout(lesson: lesson, referenceDate: entry.date)
#if os(watchOS)
                case .accessoryCorner:
                    WatchCornerLayout(lesson: lesson, referenceDate: entry.date)
#endif
                default:
                    WatchRectangularLayout(lesson: lesson, referenceDate: entry.date)
                }
            } else {
                switch family {
                case .accessoryCircular:
                    VStack(spacing: 2) {
                        Image(systemName: "sparkles")
                            .font(.headline)
                        Text("Нет")
                            .font(.caption2.bold())
                    }
                case .accessoryInline:
                    Text("🎉 Пар нет")
#if os(watchOS)
                case .accessoryCorner:
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .widgetLabel {
                            Text("Пар нет")
                        }
#endif
                default:
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Image(systemName: "sparkles")
                                .font(.headline)
                            Text("Пар нет")
                                .font(.headline)
                        }
                        if let group = entry.groupName {
                            Text(group)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
    }
}

struct WatchRectangularLayout: View {
    let lesson: Lesson
    let referenceDate: Date
    
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                if let start = lesson.fullStartDate {
                    Text(start, style: .time)
                        .font(.headline)
                        .fontWeight(.bold)
                }
                
                Spacer()
                
                Text(lesson.room.watchCleanedRoom())
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
            }
            
            Text(lesson.subject)
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(.primary)
            
            if let start = lesson.fullStartDate, start > referenceDate {
                Text(start, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let end = lesson.fullEndDate, end > referenceDate {
                Text(end, style: .timer)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct WatchCircularLayout: View {
    let lesson: Lesson
    let referenceDate: Date
    
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "books.vertical.fill")
                .font(.headline)
                .foregroundStyle(.secondary)
            
            if let start = lesson.fullStartDate, start > referenceDate {
                Text(start, style: .relative)
                    .font(.caption2.bold())
            } else if let end = lesson.fullEndDate, end > referenceDate {
                Text(end, style: .timer)
                    .font(.caption2.bold())
            } else {
                Text(lesson.room.watchCleanedRoom())
                    .font(.caption.bold())
                    .lineLimit(1)
            }
        }
        .padding(2)
    }
}

struct WatchInlineLayout: View {
    let lesson: Lesson
    let referenceDate: Date
    
    var body: some View {
        HStack {
            Image(systemName: "book.fill")
            if let start = lesson.fullStartDate, start > referenceDate {
                Text("\(start, style: .time) - \(lesson.room.watchCleanedRoom())")
            } else {
                Text(lesson.room.watchCleanedRoom())
            }
        }
    }
}

struct WatchCornerLayout: View {
    let lesson: Lesson
    let referenceDate: Date
    
    var body: some View {
        if let start = lesson.fullStartDate, start > referenceDate {
            Text(start, style: .time)
                .font(.headline)
                .widgetLabel {
                    Text(lesson.subject)
                }
        } else if let end = lesson.fullEndDate, end > referenceDate {
            Text(end, style: .timer)
                .font(.headline.monospacedDigit())
                .widgetLabel {
                    Text(lesson.subject)
                }
        } else {
            Text(lesson.room.watchCleanedRoom())
                .font(.headline)
                .widgetLabel {
                    Text(lesson.subject)
                }
        }
    }
}

extension String {
    func watchCleanedRoom() -> String {
        let pattern = "^(\\d+).*?(\\/\\d+)$"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(location: 0, length: self.utf16.count)
            if let match = regex.firstMatch(in: self, options: [], range: range) {
                if let r1 = Range(match.range(at: 1), in: self),
                   let r2 = Range(match.range(at: 2), in: self) {
                    return "\(self[r1])\(self[r2])"
                }
            }
        }
        return self
    }
}

struct WatchOSWidgetExtension: Widget {
    let kind: String = "WatchOSWidgetExtension"
    
    private var supportedFamilies: [WidgetFamily] {
        var families: [WidgetFamily] = [
            .accessoryRectangular,
            .accessoryCircular,
            .accessoryInline
        ]

#if os(watchOS)
        families.append(.accessoryCorner)
#endif

        return families
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchProvider()) { entry in
            WatchWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Следующая пара")
        .description("Таймер и информация о ближайшем занятии")
        .supportedFamilies(supportedFamilies)
    }
}
