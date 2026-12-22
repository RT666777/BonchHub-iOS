import SwiftUI

struct TeacherLessonDetailView: View {
    let lesson: TeacherLesson
    let teacherName: String

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                summaryCard

                groupsCard

                if let singleRoom = lesson.rooms.first, !lesson.hasSplitRooms {
                    RoomPhotosView(roomName: singleRoom.formattedRoom)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
        .winterBackground()
        .navigationTitle(lesson.type.isSessionEvent ? lesson.type.rawValue : "Занятие")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    Text(lesson.type.rawValue)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(lesson.type.color.opacity(0.15))
                        .foregroundStyle(lesson.type.color)
                        .clipShape(Capsule())

                    Spacer()

                    if !lesson.number.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "number")
                                .font(.caption2)
                            Text(lesson.number)
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Пара номер \(lesson.number)")
                    }
                }

                Text(lesson.subject)
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                Text(Formatters.dayTitle(for: lesson.date))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(20)

            Divider()

            HStack(alignment: .top, spacing: 0) {
                CompactDetailItem(
                    icon: "clock.fill",
                    color: .blue,
                    title: "Время",
                    value: lesson.timeRangeText
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if !lesson.hasSplitRooms {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(width: 1)
                        .padding(.vertical, 10)

                    ScheduleRoomDetailItem(
                        room: lesson.rooms.first ?? "",
                        occupancy: RoomOccupancyContext(
                            day: lesson.date,
                            lessonStart: lesson.startTime,
                            highlightTitle: "Эта пара"
                        )
                    )
                        .padding(.leading, 16)
                }
            }
            .padding(20)

            Divider()

            teacherRow
                .padding(20)
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
    }

    private var teacherRow: some View {
        CompactDetailItem(
            icon: "person.fill",
            color: .purple,
            title: "Преподаватель",
            value: teacherName
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var groupsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill")
                    .font(.caption)
                    .foregroundStyle(.teal)

                Text("Группы")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Spacer()

                Text(lesson.groupsCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)

            if lesson.groups.isEmpty {
                Text("Сервер не прислал состав групп для этого занятия.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
            } else {
                VStack(spacing: 10) {
                    ForEach(lesson.groups) { group in
                        groupRow(group)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
    }

    private func groupRow(_ group: TeacherLesson.StudentGroup) -> some View {
        HStack(spacing: 12) {
            Text(group.displayName)
                .font(.system(.body, design: .rounded))
                .fontWeight(.medium)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 8)

            if lesson.hasSplitRooms, !group.room.isEmpty {
                Label(group.room.formattedRoom, systemImage: "mappin.and.ellipse")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
