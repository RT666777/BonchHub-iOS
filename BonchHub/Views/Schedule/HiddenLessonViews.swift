import SwiftUI

struct LessonHideMenuItems: View {
    let lesson: Lesson
    var onHide: (HiddenLessonRule) -> Void = { _ in }
    @ObservedObject private var store = HiddenLessonsStore.shared

    var body: some View {
        if store.isHidden(lesson) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    _ = store.unhide(lesson)
                }
            } label: {
                Label("Вернуть в расписание", systemImage: "eye")
            }
        } else {
            Section("Скрыть из расписания") {
                LessonHideScopeButtons(lesson: lesson, onHide: onHide)
            }
        }
    }
}

struct LessonHideOption {
    let scope: HiddenLessonRule.Scope
    let title: String
    let systemImage: String

    static func all(for lesson: Lesson) -> [LessonHideOption] {
        return [
            LessonHideOption(
                scope: .once,
                title: "Только эту",
                systemImage: "calendar"
            ),
            LessonHideOption(
                scope: .sameType,
                title: "Все \(lesson.type.pluralTitle)",
                systemImage: "square.stack"
            ),
            LessonHideOption(
                scope: .subject,
                title: "Весь предмет",
                systemImage: "book.closed"
            )
        ]
    }

    @discardableResult
    func hide(_ lesson: Lesson) -> HiddenLessonRule {
        HapticManager.shared.impact(.medium)
        return withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            HiddenLessonsStore.shared.hide(lesson, scope: scope)
        }
    }
}

extension LessonHideOption {
    static func menuSections(
        for lesson: Lesson,
        onHide: @escaping (HiddenLessonRule) -> Void = { _ in },
        extra: [RowContextMenuItem] = []
    ) -> [RowContextMenuSection] {
        var sections: [RowContextMenuSection]
        if HiddenLessonsStore.shared.isHidden(lesson) {
            sections = [RowContextMenuSection(items: [
                RowContextMenuItem(title: "Вернуть в расписание", systemImage: "eye") {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        _ = HiddenLessonsStore.shared.unhide(lesson)
                    }
                }
            ])]
        } else {
            sections = [RowContextMenuSection(
                title: "Скрыть из расписания",
                items: all(for: lesson).map { option in
                    RowContextMenuItem(
                        title: option.title,
                        systemImage: option.systemImage
                    ) {
                        onHide(option.hide(lesson))
                    }
                }
            )]
        }
        if !extra.isEmpty {
            sections.append(RowContextMenuSection(items: extra))
        }
        return sections
    }
}

struct LessonHideScopeButtons: View {
    let lesson: Lesson
    var onHide: (HiddenLessonRule) -> Void = { _ in }

    var body: some View {
        ForEach(LessonHideOption.all(for: lesson), id: \.title) { option in
            Button {
                onHide(option.hide(lesson))
            } label: {
                Label(option.title, systemImage: option.systemImage)
            }
        }
    }
}

struct HiddenLessonCollapsedRow: View {
    let lessons: [Lesson]
    let isExpanded: Bool
    let offersAttendance: Bool

    private var title: String {
        if lessons.count == 1, let lesson = lessons.first {
            return lesson.cleanSubjectName
        }
        return "Скрыто \(lessons.count) \(Self.lessonsWord(lessons.count))"
    }

    private var times: String {
        lessons.map(\.startTime).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash")
                .font(.caption)

            if lessons.count == 1 {
                if !times.isEmpty {
                    Text(times)
                        .monospacedDigit()
                }
                Text(title)
                    .lineLimit(1)
            } else {
                Text(title)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !times.isEmpty {
                    Text(times)
                        .monospacedDigit()
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 4)

            if offersAttendance {
                Text("Можно отметиться")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }

            Image(systemName: "chevron.down")
                .font(.caption2.weight(.semibold))
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(isExpanded ? "Свернуть" : "Показать")
    }

    private var accessibilityLabel: String {
        if lessons.count == 1, let lesson = lessons.first {
            return "Скрытая пара: \(lesson.cleanSubjectName), \(lesson.startTime)"
        }
        let list = lessons.map { "\($0.startTime) \($0.cleanSubjectName)" }.joined(separator: ", ")
        return "\(title): \(list)"
    }

    private static func lessonsWord(_ n: Int) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return "пара" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "пары" }
        return "пар"
    }
}

struct HiddenLessonUndoToast: View {
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "eye.slash")
            Text("Пара скрыта")
            Spacer(minLength: 8)
            Button("Отменить", action: onUndo)
                .fontWeight(.semibold)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
}

struct LessonActionsSection: View {
    let lesson: Lesson
    var offersAutomarkSkip = false
    @ObservedObject private var store = HiddenLessonsStore.shared
    @ObservedObject private var skipStore = AutomarkSkipStore.shared

    var body: some View {
        let rules = store.matchingRules(for: lesson)
        let totalRules = store.currentGroupRules.count

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "ellipsis.circle")
                    .foregroundColor(.gray)
                Text("Действия")
                    .font(.headline)
                Spacer()
            }
            .padding(20)

            Divider()

            if offersAutomarkSkip {
                automarkSkipRow

                Divider()
                    .padding(.leading, 56)
            }

            if rules.isEmpty {
                Menu {
                    LessonHideScopeButtons(lesson: lesson)
                } label: {
                    actionRow(
                        icon: "eye.slash",
                        title: "Скрыть пару",
                        subtitle: "Убрать из расписания, напоминаний и подсветки «Следующая пара»",
                        tint: .red,
                        trailing: "chevron.up.chevron.down"
                    )
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "eye.slash")
                        .foregroundStyle(.secondary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Скрыта из расписания")
                            .foregroundStyle(.primary)
                        Text(rules.map(\.scopeDescription).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Вернуть") {
                        HapticManager.shared.impact(.light)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            _ = store.unhide(lesson)
                        }
                    }
                    .fontWeight(.semibold)
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }

            if totalRules > 0 {
                Divider()
                    .padding(.leading, 56)

                NavigationLink {
                    HiddenLessonsView()
                } label: {
                    actionRow(
                        icon: "list.bullet",
                        title: "Скрытые пары",
                        subtitle: nil,
                        tint: .accentColor,
                        trailing: "chevron.right",
                        badge: "\(totalRules)"
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: rules)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: skipStore.isSkipped(lesson))
    }

    @ViewBuilder
    private var automarkSkipRow: some View {
        if skipStore.isSkipped(lesson) {
            HStack(spacing: 12) {
                Image(systemName: "figure.walk.departure")
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Не пойду")
                        .foregroundStyle(.primary)
                    Text("Автопосещение пропустит эту пару")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if skipStore.isPending(lesson) {
                    ProgressView()
                } else {
                    Button("Пойду") {
                        HapticManager.shared.impact(.light)
                        Task { await skipStore.setSkipped(false, for: lesson) }
                    }
                    .fontWeight(.semibold)
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        } else {
            Button {
                HapticManager.shared.impact(.medium)
                Task { await skipStore.setSkipped(true, for: lesson) }
            } label: {
                actionRow(
                    icon: "figure.walk.departure",
                    title: "Не пойду",
                    subtitle: "Автопосещение пропустит только эту пару, предмет останется включён",
                    tint: .orange,
                    trailing: nil
                )
            }
            .buttonStyle(.plain)
            .disabled(skipStore.isPending(lesson))
        }
    }

    private func actionRow(
        icon: String,
        title: String,
        subtitle: String?,
        tint: Color,
        trailing: String?,
        badge: String? = nil
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(tint == .accentColor ? Color.primary : tint)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 8)
            if let badge {
                Text(badge)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if let trailing {
                Image(systemName: trailing)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

struct HiddenLessonsView: View {
    @ObservedObject private var store = HiddenLessonsStore.shared
    @State private var isRestoreAllConfirmationPresented = false

    var body: some View {
        let rules = store.currentGroupRules

        List {
            if rules.isEmpty {
                ContentUnavailableView(
                    "Скрытых пар нет",
                    systemImage: "eye",
                    description: Text("Зажмите пару в расписании и выберите «Скрыть пару».")
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(rules) { rule in
                        HStack(spacing: 12) {
                            Circle()
                                .fill(rule.type?.color ?? .gray)
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.subject)
                                    .lineLimit(2)
                                Text(rule.scopeDescription)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button {
                                withAnimation { store.remove(rule) }
                            } label: {
                                Label("Вернуть", systemImage: "eye")
                            }
                            .tint(.blue)
                        }
                    }
                } footer: {
                    Text("Смахните влево, чтобы вернуть пару в расписание.")
                }

                Section {
                    Toggle("Показывать в расписании", isOn: $store.showsHiddenInSchedule)
                } footer: {
                    Text("Скрытые пары остаются в дне тонкой строкой, чтобы не терялось время. Выключите, и они исчезнут совсем.")
                }

                Section {
                    Button("Вернуть все", role: .destructive) {
                        isRestoreAllConfirmationPresented = true
                    }
                }
            }
        }
        .navigationTitle("Скрытые пары")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Вернуть все скрытые пары?",
            isPresented: $isRestoreAllConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Вернуть все", role: .destructive) {
                withAnimation { store.removeAllForCurrentGroup() }
            }
        }
    }
}
