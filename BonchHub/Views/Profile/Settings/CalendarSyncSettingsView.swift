import SwiftUI

struct CalendarSyncSettingsView: View {
    @ObservedObject private var sync = CalendarSyncService.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var isEnabling = false
    @State private var isConfirmingDisable = false
    @State private var groupName = SharedScheduleManager().selectedGroup?.group_name

    var body: some View {
        Form {
            Section {
                CalendarSyncHero(
                    color: Color(uiColor: sync.calendarInfo?.color ?? CalendarSyncService.calendarColor),
                    isEnabled: sync.isEnabled
                )
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            Section {
                HStack(spacing: 12) {
                    TGIconBox(icon: "calendar", color: .red)
                    Text("Пары в Календаре")
                    Spacer(minLength: 8)
                    Toggle("Пары в Календаре", isOn: toggleBinding)
                        .labelsHidden()
                        .disabled(groupName == nil || isEnabling)
                        .confirmationDialog(
                            "Выключить синхронизацию?",
                            isPresented: $isConfirmingDisable,
                            titleVisibility: .visible
                        ) {
                            Button("Удалить календарь", role: .destructive) {
                                sync.disable(removingCalendar: true)
                            }
                            Button("Оставить календарь") {
                                sync.disable(removingCalendar: false)
                            }
                            Button("Отмена", role: .cancel) {}
                        }
                }
            } footer: {
                toggleFooter
            }

            if needsPermission {
                permissionSection
            }

            if sync.isEnabled {
                calendarSection
                eventSection
            }
        }
        .winterListBackground()
        .revealsDeepLinkRows()
        .navigationTitle("Календарь")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.default, value: sync.isEnabled)
        .animation(.default, value: needsPermission)
        .onAppear {
            groupName = SharedScheduleManager().selectedGroup?.group_name
            sync.refreshAccess()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { sync.refreshAccess() }
        }
    }

    private var toggleBinding: Binding<Bool> {
        Binding(
            get: { sync.isEnabled || isEnabling },
            set: { isOn in
                if isOn {
                    isEnabling = true
                    Task {
                        await sync.enable()
                        isEnabling = false
                    }
                } else {
                    isConfirmingDisable = true
                }
            }
        )
    }

    @ViewBuilder
    private var toggleFooter: some View {
        if groupName == nil {
            Text("Сначала выберите группу в расписании.")
        } else if sync.wasRemovedExternally && !sync.isEnabled {
            Text("Календарь удалили в «Календаре» — синхронизация выключена.")
        }
    }

    private var needsPermission: Bool {
        switch sync.access {
        case .denied, .writeOnly, .restricted: true
        case .granted, .notDetermined: false
        }
    }

    private var permissionSection: some View {
        Section {
            Button {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            } label: {
                HStack(spacing: 12) {
                    TGIconBox(icon: "exclamationmark.triangle.fill", color: .yellow)
                    Text("Открыть настройки iOS")
                        .foregroundStyle(.primary)
                }
            }
            .disabled(sync.access == .restricted)
        } footer: {
            Text(permissionFooter)
        }
    }

    private var permissionFooter: String {
        switch sync.access {
        case .writeOnly:
            "Нужен полный доступ к Календарю."
        case .restricted:
            "Доступ к Календарю ограничен на этом устройстве."
        default:
            "Доступ к Календарю выключен."
        }
    }

    private var calendarSection: some View {
        Section {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color(uiColor: sync.calendarInfo?.color ?? CalendarSyncService.calendarColor))
                    .frame(width: 12, height: 12)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sync.calendarInfo?.title ?? CalendarSyncService.calendarTitle(groupName: groupName ?? ""))
                    if let source = sync.calendarInfo?.sourceTitle, !source.isEmpty {
                        Text(source)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                statusAccessory
            }

            Button {
                CalendarSyncService.openCalendarApp()
            } label: {
                TGRow(icon: "calendar.day.timeline.left", color: .red, title: "Открыть Календарь")
            }

            Button {
                Task { await sync.syncNow() }
            } label: {
                TGRow(icon: "arrow.triangle.2.circlepath", color: .blue, title: "Обновить сейчас")
            }
            .disabled(sync.phase == .syncing)
        } header: {
            Text("Календарь")
        } footer: {
            statusFooter
        }
    }

    @ViewBuilder
    private var statusAccessory: some View {
        if sync.phase == .syncing {
            ProgressView()
        } else if sync.lastSyncAt != nil {
            Text("\(sync.eventCount) \(Self.lessonsWord(sync.eventCount))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }

    @ViewBuilder
    private var statusFooter: some View {
        if case let .failed(message) = sync.phase {
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(.red)
        }
    }

    private var eventSection: some View {
        Section {
            HStack(spacing: 12) {
                TGIconBox(icon: "bell.fill", color: .orange)
                Picker("Напоминание", selection: $sync.alarmMinutes) {
                    Text("Нет").tag(Int?.none)
                    ForEach(CalendarSyncService.alarmOptions, id: \.self) { minutes in
                        Text(minutes == 60 ? "За 1 час" : "За \(minutes) мин").tag(Int?.some(minutes))
                    }
                }
            }
            .deepLinkHighlightedRow(.calendarAlarm)
            TGToggleRow(icon: "note.text", color: .yellow, title: "Мои заметки к парам", isOn: $sync.includesNotes)
                .deepLinkHighlightedRow(.calendarNotes)
        } header: {
            Text("События")
        }
    }

    private static func lessonsWord(_ count: Int) -> String {
        let mod10 = count % 10, mod100 = count % 100
        if mod10 == 1 && mod100 != 11 { return "пара" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "пары" }
        return "пар"
    }
}

private struct CalendarSyncHero: View {
    let color: Color
    let isEnabled: Bool

    private let sample = CalendarSyncHero.sampleLesson()

    var body: some View {
        VStack(spacing: 16) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.white)
                    .frame(width: 72, height: 72)
                    .overlay {
                        VStack(spacing: 0) {
                            Text(Date.now, format: .dateTime.weekday(.abbreviated).locale(Formatters.ruLocale))
                                .font(.system(size: 12, weight: .semibold))
                                .textCase(.uppercase)
                                .foregroundStyle(.red)
                            Text(Date.now, format: .dateTime.day())
                                .font(.system(size: 36, weight: .light))
                                .foregroundStyle(.black)
                        }
                    }
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)

                Image(systemName: isEnabled ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, isEnabled ? Color.green : color)
                    .background(Circle().fill(.white).padding(2))
                    .offset(x: 8, y: 8)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.top, 8)

            VStack(spacing: 6) {
                Text("Расписание в Календаре")
                    .font(.title3.weight(.semibold))
                Text("Пары встанут рядом с вашими делами — на iPhone, Mac и Apple Watch.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            eventPreview
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }

    private var eventPreview: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(sample.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(sample.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Пример события: \(sample.title), \(sample.subtitle)")
    }

    private struct Sample {
        let title: String
        let subtitle: String
    }

    private static func sampleLesson() -> Sample {
        if let lesson = SharedScheduleManager().getNextLesson() {
            let parts = [LessonTime.displayRange(of: lesson.time), lesson.room]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return Sample(title: CalendarSyncService.eventTitle(for: lesson), subtitle: parts.joined(separator: " · "))
        }
        return Sample(title: "Высшая математика · лекция", subtitle: "10:45 — 12:20 · 345/2")
    }
}

struct CalendarSyncHubRow: View {
    @ObservedObject private var sync = CalendarSyncService.shared

    var body: some View {
        HStack(spacing: 12) {
            TGRow(icon: "calendar", color: .red, title: "Календарь")
            Spacer(minLength: 8)
            Text(sync.isEnabled ? "Вкл." : "Выкл.")
                .foregroundStyle(.secondary)
        }
    }
}
