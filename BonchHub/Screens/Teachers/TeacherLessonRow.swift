import SwiftUI

struct TeacherLessonRow: View {
    let lesson: TeacherLesson

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            timeColumn

            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(lesson.type.color)
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 3) {
                Text(lesson.subject)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)

                metadata
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Открывает подробности занятия")
    }

    private var metadata: Text {
        let separator = Text("  ·  ")
        var line = Text(lesson.type.rawValue)
        if lesson.type.isSessionEvent {
            line = line
                .foregroundStyle(lesson.type.color)
                .fontWeight(.semibold)
        }

        if !lesson.rooms.isEmpty {
            line = line + separator + Text(lesson.roomsText.formattedRoom)
        }

        if lesson.groups.count > 1 {
            line = line + separator + Text(lesson.groupsCountText).foregroundStyle(Color.accentColor)
        } else if let onlyGroup = lesson.groups.first {
            line = line + separator + Text(onlyGroup.displayName)
        }

        return line
    }

    private var timeColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(timeColumnTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            if !lesson.endTime.isEmpty {
                Text(lesson.endTime)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .frame(width: 46, alignment: .trailing)
    }

    private var timeColumnTitle: String {
        if !lesson.startTime.isEmpty { return lesson.startTime }
        return lesson.number.isEmpty ? "" : "№\(lesson.number)"
    }
}

struct TeacherLessonRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.06 : 0))
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
