import SwiftUI

struct LessonDetailView: View {
    let lesson: Lesson
    var availableAttendance: AvailableLessonResponse?
    var attendanceMark: AttendanceMarkEntry?
    @ObservedObject var viewModel: ScheduleViewModel
    @Environment(\.dismiss) var dismiss
    @StateObject private var teacherStore = TeacherDirectoryStore()
    @ObservedObject private var skipStore = AutomarkSkipStore.shared
    @AppStorage("isAutoAttendanceOn") private var isAutoAttendanceOn = false
    
    @State private var notes: String = ""
    @State private var displayProfessorNames: [String]

    init(
        lesson: Lesson,
        availableAttendance: AvailableLessonResponse?,
        attendanceMark: AttendanceMarkEntry?,
        viewModel: ScheduleViewModel
    ) {
        self.lesson = lesson
        self.availableAttendance = availableAttendance
        self.attendanceMark = attendanceMark
        self.viewModel = viewModel

        let cachedNames = TeacherService.shared.getCachedOrResolve(for: lesson.professor) ?? lesson.professor
        _displayProfessorNames = State(initialValue: Self.professorParts(from: cachedNames))
    }

    private var currentAvailableAttendance: AvailableLessonResponse? {
        if viewModel.attendanceMark(for: lesson) != nil {
            return nil
        }

        return viewModel.getAvailableAttendance(for: lesson) ?? availableAttendance
    }

    private var currentAttendanceMark: AttendanceMarkEntry? {
        viewModel.attendanceMark(for: lesson) ?? attendanceMark
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(lesson.type.rawValue)
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(lesson.type.color.opacity(0.15))
                                        .foregroundColor(lesson.type.color)
                                        .clipShape(Capsule())

                                    if let currentAttendanceMark {
                                        Label(attendanceTitle(for: currentAttendanceMark), systemImage: "checkmark.circle.fill")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(attendanceColor(for: currentAttendanceMark))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(attendanceColor(for: currentAttendanceMark).opacity(0.12))
                                            .clipShape(Capsule())
                                    }
                                }
                                
                                Spacer()
                                
                                if !lesson.number.isEmpty {
                                    HStack(spacing: 4) {
                                        Image(systemName: "number")
                                            .font(.caption2)
                                        Text(lesson.number)
                                            .font(.caption.weight(.medium))
                                    }
                                    .foregroundColor(.secondary)
                                }
                            }
                            
                            Text(lesson.subject)
                                .font(.title3.weight(.bold))
                                .fixedSize(horizontal: false, vertical: true)
                                .lineLimit(3)
                                .textSelection(.enabled)
                        }
                        .padding(20)
                        
                        Divider()
                        
                        HStack(alignment: .top, spacing: 0) {
                            CompactDetailItem(
                                icon: "clock.fill",
                                color: .blue,
                                title: "Время",
                                value: "\(lesson.startTime) — \(lesson.endTime)"
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                            
                            Rectangle()
                                .fill(Color.secondary.opacity(0.2))
                                .frame(width: 1)
                                .padding(.vertical, 10)
                            
                            ScheduleRoomDetailItem(
                                room: lesson.room,
                                occupancy: RoomOccupancyContext(day: lesson.date, lessonStart: lesson.startTime)
                            )
                                .padding(.leading, 16)
                        }
                        .padding(20)

                        RoomAfterLessonRow(
                            room: lesson.room,
                            day: lesson.date,
                            lessonStart: lesson.startTime,
                            lessonEnd: LessonTime.end(of: lesson.time)
                        )
                        
                        Divider()
                        
                        ProfessorSection(
                            displayNames: displayProfessorNames,
                            lessonKind: lesson.type.teacherTagLessonKind,
                            teacherStore: teacherStore
                        )
                        .padding(20)
                        
                        if let currentAvailableAttendance {
                            VStack(spacing: 0) {
                                Divider()
                                
                                Button {
                                    HapticManager.shared.impact(.heavy)
                                    Task {
                                        await viewModel.markAttendance(for: lesson, attendance: currentAvailableAttendance)
                                    }
                                } label: {
                                    HStack {
                                        if viewModel.isMarkingAttendance {
                                            ProgressView()
                                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                        } else {
                                            Image(systemName: "checkmark.circle.fill")
                                            Text("Отметиться")
                                        }
                                    }
                                    .font(.headline.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .padding()
                                    .background(Color.blue)
                                    .foregroundColor(.white)
                                    .cornerRadius(14)
                                }
                                .disabled(viewModel.isMarkingAttendance)
                                .padding(20)
                            }
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .scale(scale: 0.9).combined(with: .opacity)
                            ))
                        }
                    }
                    .background(Color(UIColor.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
                    
                    LessonConcurrentSection(store: viewModel.comparison, lesson: lesson)

                    LessonCourseSection(lesson: lesson)

                    LessonTasksSection(lesson: lesson)

                    if !lesson.room.isEmpty {
                        RoomPhotosView(roomName: lesson.room.formattedRoom)
                    }
                    
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Image(systemName: "note.text")
                                .foregroundColor(.orange)
                            Text("Заметки")
                                .font(.headline)
                            Spacer()
                        }
                        .padding(20)
                        
                        Divider()
                        
                        ZStack(alignment: .topLeading) {
                            if notes.isEmpty {
                                Text("Напишите что-нибудь, например: 'Не приходить на пару'...")
                                    .foregroundColor(Color(UIColor.placeholderText))
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                            }
                            
                            TextEditor(text: $notes)
                                .frame(minHeight: 120)
                                .scrollContentBackground(.hidden)
                        }
                        .padding(15)
                    }
                    .background(Color(UIColor.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)

                    LessonActionsSection(lesson: lesson, offersAutomarkSkip: canSkipAutomark)
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: currentAvailableAttendance != nil)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .winterBackground()
            .onTapGesture {
                hideKeyboard()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.close) {
                    dismiss()
                }
            }
            .onAppear {
                loadNotes()
            }
            .task {
                if isAutoAttendanceOn {
                    await skipStore.refresh()
                }
            }
            .onDisappear {
                saveNotes()
            }
            .task(id: lesson.professor) {
                await teacherStore.loadTeachers()

                if let cachedNames = TeacherService.shared.getCachedOrResolve(for: lesson.professor) {
                    displayProfessorNames = Self.professorParts(from: cachedNames)
                } else {
                    let fullName = await TeacherService.shared.fetchAndCache(for: lesson.professor)
                    displayProfessorNames = Self.professorParts(from: fullName)
                }
            }
        }
    }
    
    private var canSkipAutomark: Bool {
        isAutoAttendanceOn && skipStore.canSkip(lesson, isMarked: currentAttendanceMark != nil)
    }

    private func loadNotes() {
        if let savedNotes = UserDefaults.standard.string(forKey: lesson.noteStorageKey) {
            notes = savedNotes
        }
    }

    private func attendanceTitle(for mark: AttendanceMarkEntry) -> String {
        mark.isAutomatic ? "Автоотметка" : "Отмечено"
    }

    private func attendanceColor(for mark: AttendanceMarkEntry) -> Color {
        mark.isAutomatic ? .teal : .green
    }
    
    private func saveNotes() {
        UserDefaults.standard.set(notes, forKey: lesson.noteStorageKey)
        NotificationCenter.default.post(name: .lessonNoteDidChange, object: nil)
        CalendarSyncService.shared.scheduleUpdate()
    }
    
    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private static func professorParts(from value: String) -> [String] {
        value
            .components(separatedBy: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

private struct ProfessorSection: View {
    let displayNames: [String]
    let lessonKind: TeacherTagLessonKind?
    @ObservedObject var teacherStore: TeacherDirectoryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "person.fill")
                    .font(.caption)
                    .foregroundColor(.purple)

                Text("Преподаватель")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
            }

            if displayNames.isEmpty {
                Text("—")
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.medium)
                    .foregroundColor(.primary)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(displayNames.enumerated()), id: \.offset) { item in
                        let professorName = item.element
                        let teacher = teacherStore.bestMatch(for: professorName)

                        if let teacher {
                            VStack(alignment: .leading, spacing: 10) {
                                NavigationLink {
                                    TeacherDetailView(teacherID: teacher.id)
                                        .environmentObject(teacherStore)
                                } label: {
                                    ProfessorRow(
                                        name: professorName,
                                        ratingText: teacher.averageRatingText,
                                        reviewCountText: "\(teacher.reviewCount) \(reviewWord(for: teacher.reviewCount))",
                                        isInteractive: true
                                    )
                                }
                                .buttonStyle(.plain)

                                TeacherTagsInlineRow(
                                    teacherID: teacher.id,
                                    teacherName: teacher.shortName ?? teacher.fullName,
                                    lessonKind: lessonKind
                                )
                            }
                        } else {
                            ProfessorRow(
                                name: professorName,
                                ratingText: nil,
                                reviewCountText: nil,
                                isInteractive: false
                            )
                        }
                    }
                }
            }
        }
    }
}

private func reviewWord(for count: Int) -> String {
    let lastTwo = count % 100
    let last = count % 10

    if lastTwo >= 11 && lastTwo <= 14 {
        return "отзывов"
    }

    switch last {
    case 1:
        return "отзыв"
    case 2, 3, 4:
        return "отзыва"
    default:
        return "отзывов"
    }
}

private struct ProfessorRow: View {
    let name: String
    let ratingText: String?
    let reviewCountText: String?
    let isInteractive: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(name)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.medium)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)

                if let ratingText, let reviewCountText {
                    HStack(spacing: 6) {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundColor(.accentColor)

                        Text(ratingText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)

                        Text(reviewCountText)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            if isInteractive {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Color(UIColor.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private extension TeacherDirectoryStore {
    func bestMatch(for name: String) -> TeacherProfile? {
        let normalizedName = name.normalizedTeacherLookupKey
        guard !normalizedName.isEmpty else { return nil }

        return teachers.first(where: {
            $0.fullName.normalizedTeacherLookupKey == normalizedName
            || $0.shortName?.normalizedTeacherLookupKey == normalizedName
        }) ?? teachers.first(where: {
            $0.fullName.normalizedTeacherLookupKey.contains(normalizedName)
            || normalizedName.contains($0.fullName.normalizedTeacherLookupKey)
            || ($0.shortName?.normalizedTeacherLookupKey.contains(normalizedName) ?? false)
            || ($0.shortName.map { normalizedName.contains($0.normalizedTeacherLookupKey) } ?? false)
        })
    }
}

private extension String {
    var normalizedTeacherLookupKey: String {
        lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }
}
