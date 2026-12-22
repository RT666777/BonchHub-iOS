import Foundation

enum DeepLinkCatalog {
    struct Entry: Identifiable, Hashable {
        let title: String
        let link: DeepLink

        var id: String { link.urlString }
    }

    struct Group: Hashable {
        let title: String
        let entries: [Entry]
    }

    static let groups: [Group] = [
        Group(title: "Расписание", entries: [
            Entry(title: "Расписание", link: DeepLink(destination: .tabRoot(.schedule))),
            Entry(title: "Изменения в расписании", link: DeepLink(destination: .scheduleChanges))
        ]),
        Group(title: "Меню", entries: [
            Entry(title: "Уведомления (лента)", link: DeepLink(destination: .menu(.notifications))),
            Entry(title: "Задачи", link: DeepLink(destination: .menu(.tasks))),
            Entry(title: "Группа (объявления старосты)", link: DeepLink(destination: .menu(.group))),
            Entry(title: "Дневник", link: DeepLink(destination: .menu(.diary))),
            Entry(title: "Аттестация", link: DeepLink(destination: .menu(.attestation))),
            Entry(title: "Зачётка", link: DeepLink(destination: .menu(.zachetka))),
            Entry(title: "Учебный план", link: DeepLink(destination: .menu(.studyPlan))),
            Entry(title: "Wi-Fi", link: DeepLink(destination: .menu(.wifi))),
            Entry(title: "Автопосещение", link: DeepLink(destination: .menu(.autoAttendance))),
            Entry(title: "Навигатор", link: DeepLink(destination: .menu(.navigator))),
            Entry(title: "Пользователи", link: DeepLink(destination: .menu(.publicUsers))),
            Entry(title: "Знакомства", link: DeepLink(destination: .menu(.dating))),
            Entry(title: "Преподаватели", link: DeepLink(destination: .menu(.teachers))),
            Entry(title: "Статистика", link: DeepLink(destination: .menu(.statistics)))
        ]),
        Group(title: "Сообщения", entries: [
            Entry(title: "Сообщения", link: DeepLink(destination: .tabRoot(.messages))),
            Entry(title: "Переписка с преподавателями", link: DeepLink(destination: .messages(.teachers))),
            Entry(title: "Личные диалоги", link: DeepLink(destination: .messages(.users))),
            Entry(title: "Файлы группы", link: DeepLink(destination: .messages(.groupFiles)))
        ]),
        Group(title: "Профиль", entries: [
            Entry(title: "Профиль", link: DeepLink(destination: .tabRoot(.profile))),
            Entry(
                title: "Личный кабинет — с подсветкой",
                link: DeepLink(destination: .tabRoot(.profile), highlight: .universityAccount)
            ),
            Entry(title: "Друзья", link: DeepLink(destination: .profile(.friends))),
            Entry(title: "Заявки в друзья", link: DeepLink(destination: .profile(.friendRequests))),
            Entry(title: "Настройки уведомлений", link: DeepLink(destination: .profile(.notifications))),
            Entry(title: "Пары в Календаре", link: DeepLink(destination: .profile(.calendarSync))),
            Entry(title: "Приватность", link: DeepLink(destination: .profile(.privacy))),
            Entry(
                title: "Публичный профиль — с подсветкой",
                link: DeepLink(destination: .profile(.privacy), highlight: .publicProfile)
            ),
            Entry(title: "Учебные сведения", link: DeepLink(destination: .profile(.academicInfo))),
            Entry(title: "Приложение", link: DeepLink(destination: .profile(.appSettings))),
            Entry(
                title: "Иконка приложения — с подсветкой",
                link: DeepLink(destination: .profile(.appSettings), highlight: .appIcon)
            ),
            Entry(
                title: "«Предложить улучшение» — с подсветкой",
                link: DeepLink(destination: .tabRoot(.profile), highlight: .suggestImprovement)
            ),
            Entry(title: "Форма «Предложить улучшение»", link: DeepLink(destination: .suggestion)),
            Entry(title: "Мои предложения", link: DeepLink(destination: .profile(.mySuggestions))),
            Entry(title: "Дорожная карта", link: DeepLink(destination: .profile(.roadmap)))
        ])
    ]

    static func entry(for urlString: String) -> Entry? {
        guard let link = DeepLink(urlString: urlString) else { return nil }
        return groups.lazy.flatMap(\.entries).first { $0.link == link }
    }
}
