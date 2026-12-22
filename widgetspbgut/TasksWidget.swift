import AppIntents
import SwiftUI
import WidgetKit

struct TasksEntry: TimelineEntry {
    let date: Date
    let tasks: [TaskWidgetBridge.Entry]
}

struct TasksProvider: TimelineProvider {
    func placeholder(in context: Context) -> TasksEntry {
        TasksEntry(date: Date(), tasks: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TasksEntry) -> Void) {
        let tasks = TaskWidgetBridge.readWidgetSnapshot()
        completion(TasksEntry(date: Date(), tasks: context.isPreview && tasks.isEmpty ? Self.sample : tasks))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TasksEntry>) -> Void) {
        let now = Date()
        let tasks = TaskWidgetBridge.readWidgetSnapshot()
        var dates = Set([now])
        for task in tasks where !task.isCompleted && !task.isAllDay {
            if let due = task.dueMoment, due > now, due < now.addingTimeInterval(86_400) {
                dates.insert(due)
            }
        }
        if let midnight = Calendar.currentRu.date(byAdding: .day, value: 1, to: Calendar.currentRu.startOfDay(for: now)) {
            dates.insert(midnight)
        }
        let entries = dates.sorted().map { TasksEntry(date: $0, tasks: tasks) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600))))
    }

    static let sample: [TaskWidgetBridge.Entry] = [
        .init(clientID: "a", title: "Решить задачи 4–9", dueMoment: Date().addingTimeInterval(7200),
              isAllDay: false, lessonLine: "Математический анализ · Практика", isCompleted: false),
        .init(clientID: "b", title: "Отчёт по лабе №3", dueMoment: Date().addingTimeInterval(86_400),
              isAllDay: false, lessonLine: "Теория цепей · Лабораторная", isCompleted: false),
        .init(clientID: "c", title: "Записаться на физру", dueMoment: nil,
              isAllDay: false, lessonLine: nil, isCompleted: false)
    ]
}

struct TasksWidgetView: View {
    let entry: TasksEntry
    @Environment(\.widgetFamily) private var family

    private var limit: Int {
        switch family {
        case .systemSmall: return 3
        case .systemMedium: return 3
        case .systemLarge: return 7
        default: return 3
        }
    }

    var body: some View {
        let tasks = Array(entry.tasks.prefix(limit))
        VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
            HStack {
                Label("Задачи", systemImage: "checklist")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                Spacer()
                let open = entry.tasks.filter { !$0.isCompleted }.count
                if open > 0 {
                    Text("\(open)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if tasks.isEmpty {
                Spacer()
                Text("Задач нет")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(tasks) { task in
                    row(task)
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(URL(string: "bonchhub-demo://menu/tasks"))
    }

    private func row(_ task: TaskWidgetBridge.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle(isOn: task.isCompleted, intent: ToggleTaskFromWidgetIntent(clientID: task.clientID)) {
                EmptyView()
            }
            .toggleStyle(TaskCheckToggleStyle())

            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(family == .systemSmall ? .caption : .subheadline)
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                    .lineLimit(family == .systemSmall ? 2 : 1)
                if family != .systemSmall, let detail = detail(task) {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(isOverdue(task) ? .red : .secondary)
                        .lineLimit(1)
                }
            }
            .invalidatableContent()
        }
    }

    private func isOverdue(_ task: TaskWidgetBridge.Entry) -> Bool {
        guard !task.isCompleted, let due = task.dueMoment else { return false }
        if task.isAllDay {
            return Calendar.currentRu.startOfDay(for: due) < Calendar.currentRu.startOfDay(for: entry.date)
        }
        return due < entry.date
    }

    private func detail(_ task: TaskWidgetBridge.Entry) -> String? {
        var parts: [String] = []
        if let due = task.dueMoment {
            let calendar = Calendar.currentRu
            let day = TaskDueText.dayLabel(due, now: entry.date, calendar: calendar, omitNear: false)
            parts.append(task.isAllDay ? (day ?? "") : [day, TaskDueText.timeString(due, calendar: calendar)].compactMap { $0 }.joined(separator: ", "))
        }
        if let lesson = task.lessonLine { parts.append(lesson) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct TaskCheckToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                .font(.body)
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(configuration.isOn ? "Выполнено" : "Не выполнено")
    }
}

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TaskWidgetBridge.widgetKind, provider: TasksProvider()) { entry in
            TasksWidgetView(entry: entry)
        }
        .configurationDisplayName("Задачи")
        .description("Ближайшие задачи — отмечайте прямо с экрана «Домой».")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
