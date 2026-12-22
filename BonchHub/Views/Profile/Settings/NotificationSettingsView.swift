import SwiftUI
import Combine
import UserNotifications

struct NotificationSettingsView: View {
    @ObservedObject var viewModel: ProfileViewModel
    @ObservedObject private var preferences = NotificationPreferencesStore.shared

    var body: some View {
        Form {
            Section {
                TGToggleRow(
                    icon: "bell.fill",
                    color: .red,
                    title: "Уведомления",
                    isOn: Binding(
                        get: { viewModel.isNotificationsOn },
                        set: { viewModel.handleNotificationToggle($0) }
                    )
                )
                .deepLinkHighlightedRow(.notificationsMaster)
            }

            if viewModel.isNotificationsOn && !viewModel.isSystemNotificationsEnabled {
                systemPermissionSection
            }

            if viewModel.isNotificationsOn {
                Section {
                    TGToggleRow(icon: "calendar.badge.clock", color: .orange, title: "Начало занятий", isOn: $viewModel.isClassStartNotificationsOn)
                        .deepLinkHighlightedRow(.notificationsClassStart)
                    if viewModel.isClassStartNotificationsOn {
                        HStack(spacing: 12) {
                            TGIconBox(icon: "timer", color: .orange)
                            Picker("Напоминать за", selection: Binding(
                                get: { preferences.pairBeforeMinutes },
                                set: { preferences.setPairBeforeMinutes($0) }
                            )) {
                                ForEach(pairBeforeOptions, id: \.self) { minutes in
                                    Text("\(minutes) мин").tag(minutes)
                                }
                            }
                        }
                        .deepLinkHighlightedRow(.notificationsClassStartLead)
                    }
                    TGToggleRow(icon: "arrow.triangle.2.circlepath", color: .blue, title: "Изменения расписания", isOn: $viewModel.isScheduleChangesNotificationsOn)
                        .deepLinkHighlightedRow(.notificationsScheduleChanges)
                } header: {
                    Text("Расписание")
                } footer: {
                    Text("Напоминание о паре ставит сам телефон по сохранённому расписанию выбранной группы — оно придёт и без интернета.")
                }

                Section {
                    preferenceToggle(NotificationPrefKey.diary, icon: "rosette", color: .purple, title: "Оценки на занятиях")
                        .deepLinkHighlightedRow(.notificationsDiary)
                    preferenceToggle(NotificationPrefKey.absence, icon: "xmark.circle.fill", color: .red, title: "Пропуски")
                        .deepLinkHighlightedRow(.notificationsAbsence)
                    preferenceToggle(NotificationPrefKey.zachetka, icon: "list.bullet.rectangle.portrait.fill", color: .purple, title: "Оценки в зачётке")
                        .deepLinkHighlightedRow(.notificationsZachetka)
                    preferenceToggle(NotificationPrefKey.attestation, icon: "chart.bar.doc.horizontal.fill", color: .teal, title: "Аттестации")
                        .deepLinkHighlightedRow(.notificationsAttestation)
                    preferenceToggle(NotificationPrefKey.groupFiles, icon: "folder.fill", color: .blue, title: "Файлы группы")
                        .deepLinkHighlightedRow(.notificationsGroupFiles)
                    TGToggleRow(icon: "envelope.fill", color: .green, title: "Сообщения от преподавателей", isOn: $viewModel.isNewMessagesNotificationsOn)
                        .deepLinkHighlightedRow(.notificationsTeacherMessages)
                    TGToggleRow(icon: "checkmark.seal.fill", color: .indigo, title: "Автопосещение", isOn: $viewModel.isAutoAttendanceNotificationsOn)
                        .deepLinkHighlightedRow(.notificationsAutoAttendance)
                } header: {
                    Text("Учёба")
                } footer: {
                    Text("Приходят, когда привязан личный кабинет. Оценки и пропуски — из дневника, с предметом и датой; зачётка обновляется в сессию.")
                }

                Section {
                    preferenceToggle(NotificationPrefKey.groupAnnouncements, icon: "megaphone.fill", color: .indigo, title: "Объявления группы")
                        .deepLinkHighlightedRow(.notificationsGroupAnnouncements)
                    preferenceToggle(NotificationPrefKey.groupHomework, icon: "book.closed.fill", color: .indigo, title: "Задания группы")
                        .deepLinkHighlightedRow(.notificationsGroupHomework)
                } header: {
                    Text("Группа")
                } footer: {
                    Text("Объявления — только важные: остальные появляются в плашке над расписанием. Задания — вечерней сводкой на завтра в 19:00 и сразу, если задано на сегодня.")
                }

                Section {
                    TGToggleRow(icon: "bubble.left.and.bubble.right.fill", color: .mint, title: "Сообщения в мессенджере", isOn: $viewModel.isMessengerMessagesNotificationsOn)
                        .deepLinkHighlightedRow(.notificationsMessenger)
                    preferenceToggle(NotificationPrefKey.socialFollow, icon: "person.2.fill", color: .pink, title: "Заявки в друзья")
                        .deepLinkHighlightedRow(.notificationsFriendRequests)
                    preferenceToggle(NotificationPrefKey.reviewComment, icon: "text.bubble.fill", color: .orange, title: "Ответы к отзывам")
                        .deepLinkHighlightedRow(.notificationsReviewReplies)
                } header: {
                    Text("Общение")
                } footer: {
                    Text("Ответы — на ваши отзывы о преподавателях и на ваши комментарии под ними.")
                }

                Section {
                    preferenceToggle(NotificationPrefKey.wallPost, icon: "square.and.pencil", color: .orange, title: "Записи на моей стене")
                        .deepLinkHighlightedRow(.notificationsWallPosts)
                    preferenceToggle(NotificationPrefKey.wallComment, icon: "bubble.left.and.bubble.right.fill", color: .teal, title: "Комментарии на стене")
                        .deepLinkHighlightedRow(.notificationsWallComments)
                } header: {
                    Text("Стена")
                } footer: {
                    Text("Комментарии — к вашим записям и к любым записям на вашей стене.")
                }

                Section {
                    preferenceToggle(NotificationPrefKey.feedReply, icon: "arrowshape.turn.up.left.fill", color: .blue, title: "Ответы в ленте")
                        .deepLinkHighlightedRow(.notificationsFeedReplies)
                } header: {
                    Text("Лента")
                } footer: {
                    Text("Ответы на ваши записи в ленте и на ваши ответы под чужими.")
                }

                Section(footer: Text("Уведомления о смене этапа ваших обращений в разделе «Мои предложения».")) {
                    preferenceToggle(NotificationPrefKey.suggestionStatus, icon: "lightbulb.max.fill", color: .indigo, title: "Статус моих предложений")
                        .deepLinkHighlightedRow(.notificationsSuggestionStatus)
                }

                Section(footer: Text("Если выключить, вместо текста сообщения, записи или ответа в уведомлении будет только «Новое сообщение».")) {
                    preferenceToggle(NotificationPrefKey.messagesFullText, icon: "eye.fill", color: .gray, title: "Показывать текст")
                        .deepLinkHighlightedRow(.notificationsFullText)
                }
            }
        }
        .winterListBackground()
        .revealsDeepLinkRows()
        .navigationTitle("Настройки уведомлений")
        .navigationBarTitleDisplayMode(.inline)
        .task { await preferences.reload() }
    }

    private var pairBeforeOptions: [Int] {
        let options = NotificationPreferencesStore.pairBeforeOptions
        let current = preferences.pairBeforeMinutes
        return options.contains(current) ? options : (options + [current]).sorted()
    }

    @ViewBuilder
    private var systemPermissionSection: some View {
        Section {
            Button {
                if viewModel.systemNotificationStatus == .notDetermined {
                    Task { _ = await viewModel.requestSystemNotificationsIfNeeded() }
                } else {
                    viewModel.openSystemSettings()
                }
            } label: {
                HStack(spacing: 12) {
                    TGIconBox(icon: "exclamationmark.triangle.fill", color: .yellow)
                    Text(viewModel.systemNotificationStatus == .notDetermined
                         ? "Разрешить уведомления"
                         : "Открыть настройки iOS")
                }
            }
        } footer: {
            Text("Уведомления выключены в настройках iOS — пока их не разрешить, ни одно из них не придёт.")
        }
    }

    private func preferenceToggle(_ key: String, icon: String, color: Color, title: String) -> some View {
        TGToggleRow(
            icon: icon,
            color: color,
            title: title,
            isOn: Binding(
                get: { preferences.isOn(key) },
                set: { preferences.setOn(key, $0) }
            )
        )
    }
}
