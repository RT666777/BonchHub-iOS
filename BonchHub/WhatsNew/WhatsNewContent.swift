import Foundation

nonisolated struct WhatsNewLink: Hashable {
    let title: String
    let url: URL
}

nonisolated struct WhatsNewFeature: Hashable, Identifiable {
    let symbolName: String
    let title: String
    let details: String
    let link: WhatsNewLink?

    var id: String { "\(symbolName)|\(title)" }

    init(symbolName: String, title: String, details: String, link: WhatsNewLink? = nil) {
        self.symbolName = symbolName
        self.title = title
        self.details = details
        self.link = link
    }
}

nonisolated struct WhatsNewPage: Hashable {
    let releaseKey: String
    let title: String
    let features: [WhatsNewFeature]
    let continueTitle: String
}

nonisolated extension WhatsNewPage {
    static let current = WhatsNewPage(
        releaseKey: "4",
        title: "Что нового в Bonch Hub",
        features: [
            WhatsNewFeature(
                symbolName: "person.3",
                title: "Группа",
                details: "Староста публикует задания и объявления один раз — и вся группа видит их в задачах к паре и в плашке над расписанием. Предложить задание может любой: староста подтвердит. История — в меню, раздел «Группа»."
            ),
            WhatsNewFeature(
                symbolName: "calendar.badge.clock",
                title: "Расписание",
                details: "Изменения расписания в виде карточек «было → стало». Занятия преподавателя — одной строкой со списком групп и счётчиком пар за день. Исправлен сдвиг дня в часовых поясах западнее Москвы."
            ),
            WhatsNewFeature(
                symbolName: "map",
                title: "Карта и навигатор",
                details: "Аудитория в карточке пары открывается на карте корпуса с готовым маршрутом. Исправлены недостижимые аудитории и неверный корпус у совпадающих номеров."
            ),
            WhatsNewFeature(
                symbolName: "folder",
                title: "Сообщения",
                details: "«Преподаватели» теперь первый раздел. «Файлы группы» открываются кнопкой-папкой."
            ),
            WhatsNewFeature(
                symbolName: "paperplane",
                title: "Ещё",
                details: "Убраны подлагивания на экране пользователей, «Все уведомления» переименованы в «Уведомления». Полный список изменений версии 1.5 — в нашем Telegram-канале.",
                link: WhatsNewLink(
                    title: "Открыть канал",
                    url: URL(string: "https://telegram.me/bonch_hub")!
                )
            )
        ],
        continueTitle: "Продолжить"
    )
}
