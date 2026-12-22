import Foundation

nonisolated enum RoadmapStage: String, Codable, Hashable, CaseIterable {
    case planned
    case inProgress = "in_progress"
    case released

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RoadmapStage(rawValue: raw) ?? .planned
    }
}

nonisolated enum RoadmapTopic: String, Codable, Hashable, CaseIterable {
    case schedule, navigator, messenger, profile, teachers, study, other

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RoadmapTopic(rawValue: raw) ?? .other
    }
}

nonisolated struct RoadmapItem: Codable, Hashable, Identifiable {
    var id: String
    var symbolName: String
    var topic: RoadmapTopic
    var title: String
    var details: String
    var link: String?
    var isHidden: Bool

    enum CodingKeys: String, CodingKey {
        case id, topic, title, details, link
        case symbolName = "symbol"
        case isHidden = "hidden"
    }

    init(
        id: String,
        symbolName: String,
        topic: RoadmapTopic,
        title: String,
        details: String,
        link: String? = nil,
        isHidden: Bool = false
    ) {
        self.id = id
        self.symbolName = symbolName
        self.topic = topic
        self.title = title
        self.details = details
        self.link = link
        self.isHidden = isHidden
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        symbolName = try container.decode(String.self, forKey: .symbolName)
        topic = try container.decodeIfPresent(RoadmapTopic.self, forKey: .topic) ?? .other
        title = try container.decode(String.self, forKey: .title)
        details = try container.decodeIfPresent(String.self, forKey: .details) ?? ""
        link = try container.decodeIfPresent(String.self, forKey: .link)
        isHidden = try container.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
    }
}

nonisolated struct RoadmapMilestone: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var stage: RoadmapStage
    var progress: Int?
    var date: String?
    var isHidden: Bool
    var items: [RoadmapItem]

    enum CodingKeys: String, CodingKey {
        case id, title, stage, progress, date, items
        case isHidden = "hidden"
    }

    init(
        id: String,
        title: String,
        stage: RoadmapStage,
        progress: Int? = nil,
        date: String? = nil,
        isHidden: Bool = false,
        items: [RoadmapItem]
    ) {
        self.id = id
        self.title = title
        self.stage = stage
        self.progress = progress
        self.date = date
        self.isHidden = isHidden
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        stage = try container.decode(RoadmapStage.self, forKey: .stage)
        progress = try container.decodeIfPresent(Int.self, forKey: .progress)
        date = try container.decodeIfPresent(String.self, forKey: .date)
        isHidden = try container.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
        items = try container.decodeIfPresent([RoadmapItem].self, forKey: .items) ?? []
    }

    var progressFraction: Double {
        Double(min(max(progress ?? 0, 0), 100)) / 100
    }
}

nonisolated struct RoadmapDocument: Codable, Hashable {
    var revision: Int
    var updatedAt: String?
    var milestones: [RoadmapMilestone]

    var visible: RoadmapDocument {
        var copy = self
        copy.milestones = milestones.compactMap { milestone in
            guard !milestone.isHidden else { return nil }
            var shown = milestone
            shown.items = milestone.items.filter { !$0.isHidden }
            return shown
        }
        return copy
    }
}

nonisolated extension RoadmapDocument {
    static let bundled = RoadmapDocument(revision: 0, updatedAt: nil, milestones: [
        RoadmapMilestone(id: "planned", title: "В планах", stage: .planned, items: [
            RoadmapItem(id: "chat-photos", symbolName: "photo.on.rectangle.angled", topic: .messenger,
                        title: "Фото в чатах", details: "Альбомы до 10 фото с подписью."),
            RoadmapItem(id: "chat-reactions", symbolName: "face.smiling", topic: .messenger,
                        title: "Реакции на сообщения", details: "Как на отзывах — долгим нажатием на пузырь."),
            RoadmapItem(id: "chat-swipe-reply", symbolName: "arrowshape.turn.up.left", topic: .messenger,
                        title: "Ответ свайпом", details: "Смахните сообщение влево, чтобы ответить на него.")
        ]),
        RoadmapMilestone(id: "v1-9", title: "Версия 1.9", stage: .inProgress, progress: 90, items: [
            RoadmapItem(id: "feed", symbolName: "newspaper", topic: .profile,
                        title: "Лента записей", details: "Подписки, реакции и записи со стен — рядом с меню или отдельной вкладкой.",
                        link: "bonchhub-demo://menu/feed"),
            RoadmapItem(id: "tasks", symbolName: "checklist", topic: .schedule,
                        title: "Задачи к парам", details: "Задания прямо у пары, напоминание и виджет.",
                        link: "bonchhub-demo://menu/tasks"),
            RoadmapItem(id: "group-compare", symbolName: "person.2", topic: .schedule,
                        title: "Сравнение с другой группой", details: "Общие перерывы, когда можно уйти домой вместе, и номер учебной недели в шапке."),
            RoadmapItem(id: "college-moika", symbolName: "building.2", topic: .navigator,
                        title: "Колледж на Мойке", details: "Второе здание в навигаторе и выбор здания в заголовке.",
                        link: "bonchhub-demo://menu/navigator"),
            RoadmapItem(id: "everyday-polish", symbolName: "slider.horizontal.3", topic: .other,
                        title: "Удобнее каждый день", details: "Оценки и пропуски в уведомлениях, перенос вкладок зажатием, преподаватели по кафедре и «на паре».")
        ]),
        RoadmapMilestone(id: "v1-8", title: "Версия 1.8", stage: .released, date: "1 октября", items: [
            RoadmapItem(id: "study-plan", symbolName: "graduationcap", topic: .study,
                        title: "Учебный план", details: "Предметы по курсам, экзамены и зачёты.",
                        link: "bonchhub-demo://menu/study-plan"),
            RoadmapItem(id: "review-photos", symbolName: "photo", topic: .teachers,
                        title: "Фото в отзывах", details: "До 4 фото над текстом отзыва."),
            RoadmapItem(id: "map-rotation", symbolName: "safari", topic: .navigator,
                        title: "Поворот карты", details: "Двумя пальцами, а компас выпрямит её."),
            RoadmapItem(id: "profile-wall", symbolName: "text.bubble", topic: .profile,
                        title: "Стена в профиле", details: "Записи с фото, реакциями и комментариями."),
            RoadmapItem(id: "week-view", symbolName: "calendar", topic: .schedule,
                        title: "Вся неделя сразу", details: "Все дни расписания на одном экране.")
        ]),
        RoadmapMilestone(id: "v1-7", title: "Версия 1.7", stage: .released, date: "16 сентября", items: [
            RoadmapItem(id: "navigator", symbolName: "map", topic: .navigator,
                        title: "Навигатор по корпусу", details: "Карта этажей и маршрут до аудитории."),
            RoadmapItem(id: "semester-progress", symbolName: "chart.bar.doc.horizontal", topic: .study,
                        title: "Ход семестра", details: "«Лекция 3 из 10» на карточке пары.",
                        link: "bonchhub-demo://menu/semester-progress"),
            RoadmapItem(id: "awards", symbolName: "rosette", topic: .profile,
                        title: "Награды", details: "Анимированные медали в профиле."),
            RoadmapItem(id: "teacher-tags", symbolName: "tag", topic: .teachers,
                        title: "Теги преподавателей", details: "Голоса за и против, свои теги.")
        ]),
        RoadmapMilestone(id: "v1-6", title: "Версия 1.6", stage: .released, date: "11 сентября", items: [
            RoadmapItem(id: "wifi", symbolName: "wifi", topic: .other,
                        title: "Wi-Fi вуза", details: "Подключение одной кнопкой из меню.",
                        link: "bonchhub-demo://menu/wifi"),
            RoadmapItem(id: "favorite-groups", symbolName: "star", topic: .schedule,
                        title: "Избранные группы", details: "Быстрый выбор чужого расписания."),
            RoadmapItem(id: "online-rail", symbolName: "circle.fill", topic: .messenger,
                        title: "Кто сейчас в сети", details: "Полка над каталогом профилей.")
        ]),
        RoadmapMilestone(id: "v1-5", title: "Версия 1.5", stage: .released, date: "4 сентября", items: [
            RoadmapItem(id: "schedule-changes", symbolName: "calendar.badge.clock", topic: .schedule,
                        title: "Изменения расписания", details: "Карточки «было → стало»."),
            RoadmapItem(id: "room-on-map", symbolName: "mappin.and.ellipse", topic: .navigator,
                        title: "Аудитория на карте", details: "Из карточки пары — сразу с маршрутом."),
            RoadmapItem(id: "group-files", symbolName: "folder", topic: .messenger,
                        title: "Файлы группы", details: "Открываются кнопкой-папкой в сообщениях.",
                        link: "bonchhub-demo://messages/files")
        ])
    ])
}
