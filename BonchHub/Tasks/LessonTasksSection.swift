import SwiftUI

struct LessonTasksSection: View {
    let lesson: Lesson

    @State private var editorMode: TaskEditorView.Mode?

    private var store: TasksStore { TasksStore.shared }

    private var link: TaskLessonLink? {
        guard let group = TaskLessonCatalog.currentGroup else { return nil }
        return TaskLessonLink(lesson: lesson, groupID: group.id, groupName: group.name)
    }

    private var tasks: [TaskItem] {
        guard let link else { return [] }
        return store.tasks(for: link.key)
    }

    var body: some View {
        if let link {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "checklist")
                        .foregroundStyle(.blue)
                    Text("Задачи к паре")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button {
                        editorMode = .create(lesson: link)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Color.blue)
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .contentShape(Rectangle())
                    .padding(-10)
                    .accessibilityLabel("Добавить задачу")
                }
                .padding(20)

                Divider()

                if tasks.isEmpty {
                    Text("Пока нет задач. Добавьте, что нужно сделать к этой паре.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(20)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                            if index > 0 {
                                Divider().padding(.leading, 56)
                            }
                            LessonTaskRow(task: task) {
                                store.setCompleted(task.clientID, !task.isCompleted)
                                if !task.isCompleted {
                                    HapticManager.shared.notification(.success)
                                } else {
                                    HapticManager.shared.selection()
                                }
                            } onOpen: {
                                editorMode = .edit(clientID: task.clientID)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
            .sheet(item: $editorMode) { mode in
                NavigationStack {
                    TaskEditorView(mode: mode)
                }
            }
        }
    }
}

extension TaskEditorView.Mode: Identifiable {
    var id: String {
        switch self {
        case let .edit(clientID): return "edit-\(clientID)"
        case let .create(lesson): return "create-\(lesson.map { TaskDates.dayString($0.day) + $0.pairNumber + $0.subject } ?? "")"
        }
    }
}

private struct LessonTaskRow: View {
    let task: TaskItem
    let onToggle: () -> Void
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button(action: onToggle) {
                TaskCheckmark(isCompleted: task.isCompleted)
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isCompleted ? "Выполнено" : "Не выполнено")

            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .strikethrough(task.isCompleted, color: .secondary)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                    if let shared = task.shared {
                        Label(shared.caption(isMine: GroupBoardStore.shared.post(shared.postID)?.isMine ?? false),
                              systemImage: "person.2.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .labelStyle(SharedCaptionLabelStyle(isCompleted: task.isCompleted))
                    } else if let notes = task.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .animation(.default, value: task.isCompleted)
    }
}

private struct SharedCaptionLabelStyle: LabelStyle {
    let isCompleted: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
                .foregroundStyle(isCompleted ? Color.secondary : Color.indigo)
                .imageScale(.small)
            configuration.title
        }
    }
}

struct TaskCheckmark: View {
    let isCompleted: Bool

    var body: some View {
        CheckControlView(isCompleted: isCompleted)
            .frame(width: 24, height: 24)
            .allowsHitTesting(false)
            .contentShape(Rectangle())
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
    }

    private struct CheckControlView: UIViewRepresentable {
        let isCompleted: Bool

        func makeUIView(context: Context) -> TaskCheckControl {
            let control = TaskCheckControl()
            control.isUserInteractionEnabled = false
            control.reset(checked: isCompleted)
            return control
        }

        func updateUIView(_ control: TaskCheckControl, context: Context) {
            control.setChecked(isCompleted, animated: true)
        }
    }
}
