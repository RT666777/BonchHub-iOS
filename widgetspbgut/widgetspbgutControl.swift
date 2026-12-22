import WidgetKit
import SwiftUI

struct Provider: TimelineProvider {
    let manager = SharedScheduleManager()
    private let calendar = Calendar.currentRu
    
    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), lesson: nil, groupName: "ИСТ-2522")
    }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> ()) {
        let entry = SimpleEntry(date: Date(), lesson: manager.getNextLesson(), groupName: manager.selectedGroup?.group_name)
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> ()) {
        let currentDate = Date()
        let entries = makeEntries(from: currentDate)
        let reloadDate = entries.last.flatMap {
            calendar.date(byAdding: .minute, value: 30, to: $0.date)
        } ?? calendar.date(byAdding: .minute, value: 30, to: currentDate) ?? currentDate.addingTimeInterval(1800)
        let timeline = Timeline(entries: entries, policy: .after(reloadDate))
        completion(timeline)
    }

    private func makeEntries(from currentDate: Date) -> [SimpleEntry] {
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
                SimpleEntry(date: date, lesson: manager.getNextLesson(at: date), groupName: groupName)
            }
    }
}

struct SimpleEntry: TimelineEntry {
    let date: Date
    let lesson: Lesson?
    let groupName: String?
}

struct NextLessonWidgetEntryView: View {
    var entry: Provider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            if let lesson = entry.lesson {
                if family == .systemMedium {
                    MediumLessonLayout(lesson: lesson, groupName: entry.groupName, referenceDate: entry.date)
                } else if family == .accessoryRectangular {
                    LockScreenLessonLayout(lesson: lesson, referenceDate: entry.date)
                } else if family == .accessoryCircular {
                    CircularLessonLayout(lesson: lesson, referenceDate: entry.date)
                } else if family == .accessoryInline {
                    InlineLessonLayout(lesson: lesson, referenceDate: entry.date)
                } else {
                    SmallLessonLayout(lesson: lesson, groupName: entry.groupName, referenceDate: entry.date)
                }
            } else {
                if family == .accessoryRectangular || family == .accessoryCircular || family == .accessoryInline {
                     Text("Нет пар")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                } else {
                    NoLessonView(groupName: entry.groupName)
                }
            }
        }
        .containerBackground(for: .widget) {
             if family == .accessoryRectangular || family == .accessoryCircular || family == .accessoryInline {
                 Color.clear
             } else {
                 Color(uiColor: .systemBackground)
             }
        }
    }
}

struct LockScreenLessonLayout: View {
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
                
                Text(lesson.room.cleanedRoom())
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
            }
            
            Text(lesson.subject)
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(.primary)
            
            if let start = lesson.fullStartDate, start > referenceDate {
                 Text(start, style: .timer)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else if let end = lesson.fullEndDate, end > referenceDate {
                 Text(end, style: .timer)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct CircularLessonLayout: View {
    let lesson: Lesson
    let referenceDate: Date
    
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "books.vertical.fill")
                .font(.headline)
                .foregroundStyle(.secondary)
            
            if let start = lesson.fullStartDate, start > referenceDate {
                Text(start, style: .time)
                    .font(.caption2.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else if let end = lesson.fullEndDate, end > referenceDate {
                 Text(end, style: .timer)
                    .font(.caption2.bold())
            } else {
                Text(lesson.room.cleanedRoom())
                    .font(.caption.bold())
                    .lineLimit(1)
            }
        }
        .padding(2)
    }
}

struct InlineLessonLayout: View {
    let lesson: Lesson
    let referenceDate: Date
    
    var body: some View {
        HStack {
            Image(systemName: "book.fill")
            if let start = lesson.fullStartDate, start > referenceDate {
                Text("\(start, style: .time) - \(lesson.room.cleanedRoom())")
            } else {
                Text(lesson.room.cleanedRoom())
            }
        }
    }
}

extension String {
    func cleanedRoom() -> String {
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

struct SmallLessonLayout: View {
    let lesson: Lesson
    let groupName: String?
    let referenceDate: Date
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                if let group = groupName {
                    Text(group)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                        .background(Color.accentColor.opacity(0.1))
                        .clipShape(Capsule())
                }

                Spacer(minLength: 6)

                Text(lesson.room.cleanedRoom())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.bottom, 6)
            
            Text(lesson.subject)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            
            Spacer()
            
            if let start = lesson.fullStartDate, start > referenceDate {
                SmallLessonTimeRow(
                    timeTitle: "Начало",
                    time: start,
                    timeColor: Color.accentColor,
                    timerTitle: "Через"
                )
            } else if let end = lesson.fullEndDate, end > referenceDate {
                SmallLessonTimeRow(
                    timeTitle: "Конец",
                    time: end,
                    timeColor: .green,
                    timerTitle: "Осталось"
                )
            }

            Spacer()
            
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                
                Text(lesson.professor)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
    }
}

struct SmallLessonTimeRow: View {
    let timeTitle: String
    let time: Date
    let timeColor: Color
    let timerTitle: String

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(timeTitle)

                Spacer(minLength: 8)

                Text(timerTitle)
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(time, style: .time)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(timeColor)
                    .lineLimit(1)
                    .fixedSize()

                Text(time, style: .timer)
                    .font(.system(.subheadline, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

struct MediumLessonLayout: View {
    let lesson: Lesson
    let groupName: String?
    let referenceDate: Date
    
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(lesson.fullStartDate ?? Date(), style: .time)
                    .font(.system(.title, design: .rounded).weight(.heavy))
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(lesson.room.cleanedRoom())
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.primary)
                    .padding(.top, 4)
                
                Spacer()
                
                if let group = groupName {
                    Text(group)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                        .background(Color.secondary.opacity(0.1))
                        .clipShape(Capsule())
                }
            }
            .frame(width: 100, alignment: .leading)
            
            Rectangle()
                .fill(.quinary)
                .frame(width: 1)
                .padding(.vertical, 8)
            
            VStack(alignment: .leading, spacing: 6) {
                Text(lesson.subject)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.9)
                
                if let start = lesson.fullStartDate, start > referenceDate {
                    HStack(spacing: 6) {
                        Image(systemName: "hourglass")
                        Text(start, style: .timer)
                    }
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(Color.accentColor)
                } else if let end = lesson.fullEndDate, end > referenceDate {
                    HStack(spacing: 6) {
                        Image(systemName: "hourglass.bottomhalf.filled")
                        Text(end, style: .timer)
                    }
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(.green)
                }
                
                Spacer()
                
                HStack(spacing: 6) {
                    Image(systemName: "person.fill")
                    Text(lesson.professor)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(16)
    }
}

struct NoLessonView: View {
    let groupName: String?
    
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.1))
                    .frame(width: 50, height: 50)
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.bottom, 4)
            
            Text("Пар нет")
                .font(.headline)
            
            if let group = groupName {
                Text(group)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

@main
struct SPbGUTWidgets: WidgetBundle {
    var body: some Widget {
        NextLessonWidget()
        TasksWidget()
    }
}

struct NextLessonWidget: Widget {
    let kind: String = "NextLessonWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            NextLessonWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Следующая пара")
        .description("Таймер и информация о ближайшем занятии")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
        .contentMarginsDisabled()
    }
}
