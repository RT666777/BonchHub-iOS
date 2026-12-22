import Foundation

nonisolated enum DatingCatalog {
    static let prompts: [DatingPrompt] = [
        DatingPrompt(id: "worst_pair", text: "Самая тяжёлая пара в моём расписании"),
        DatingPrompt(id: "best_pair", text: "Лучшая пара за всё время учёбы"),
        DatingPrompt(id: "between_pairs", text: "Где я сижу между парами"),
        DatingPrompt(id: "food_near", text: "Где поесть рядом с Бончем"),
        DatingPrompt(id: "last_search", text: "Мой последний запрос в поисковике"),
        DatingPrompt(id: "stipend", text: "На что уходит стипендия"),
        DatingPrompt(id: "late_reason", text: "Причина моего последнего опоздания"),
        DatingPrompt(id: "rewatch", text: "Что я пересматриваю в сотый раз"),
        DatingPrompt(id: "dont_argue", text: "Тема, о которой со мной лучше не спорить"),
        DatingPrompt(id: "screen_time", text: "Приложение, где я провожу больше всего времени"),
        DatingPrompt(id: "unpopular", text: "Непопулярное мнение"),
        DatingPrompt(id: "geek_out", text: "Могу часами говорить о"),
        DatingPrompt(id: "session_hack", text: "Мой лайфхак для сессии"),
        DatingPrompt(id: "team_role", text: "В командном проекте я тот, кто"),
        DatingPrompt(id: "two_truths", text: "Две правды и одна ложь"),
        DatingPrompt(id: "song", text: "Песня, которую я сейчас слушаю на повторе"),
        DatingPrompt(id: "spb_place", text: "Моё место в Петербурге"),
        DatingPrompt(id: "perfect_day", text: "Как я провожу выходные"),
        DatingPrompt(id: "weird_fact", text: "Неочевидный факт обо мне"),
        DatingPrompt(id: "never", text: "Никогда не откажусь от"),
        DatingPrompt(id: "learning", text: "Сейчас учусь"),
        DatingPrompt(id: "travel", text: "Куда поехать на каникулах"),
        DatingPrompt(id: "together", text: "Составь мне компанию в"),
    ]

    static let retiredPrompts: [DatingPrompt] = [
        DatingPrompt(id: "green_flag", text: "Что я ценю в людях"),
        DatingPrompt(id: "after_bonch", text: "После Бонча я хочу"),
        DatingPrompt(id: "first_date", text: "Хорошая первая встреча — это"),
        DatingPrompt(id: "simple_joy", text: "Что меня радует"),
        DatingPrompt(id: "looking_for", text: "Ищу того, кто"),
        DatingPrompt(id: "superpower", text: "Что у меня хорошо получается"),
    ]

    struct InterestGroup: Identifiable, Hashable, Sendable {
        let id: String
        let title: String
        let interests: [DatingInterest]
    }

    static let interestGroups: [InterestGroup] = [
        InterestGroup(id: "tech", title: "Технологии", interests: [
            DatingInterest(id: "programming", title: "Программирование", emoji: "💻"),
            DatingInterest(id: "gamedev", title: "Геймдев", emoji: "🕹️"),
            DatingInterest(id: "hackathons", title: "Хакатоны", emoji: "⚡️"),
            DatingInterest(id: "networks", title: "Сети и связь", emoji: "🌐"),
            DatingInterest(id: "robotics", title: "Робототехника", emoji: "🤖"),
            DatingInterest(id: "ai", title: "Нейросети", emoji: "🧠"),
            DatingInterest(id: "design", title: "Дизайн", emoji: "🎨"),
            DatingInterest(id: "security", title: "Кибербез", emoji: "🔐"),
            DatingInterest(id: "radio", title: "Радиотехника", emoji: "📡"),
            DatingInterest(id: "electronics", title: "Электроника", emoji: "🔌"),
        ]),
        InterestGroup(id: "creative", title: "Творчество", interests: [
            DatingInterest(id: "music", title: "Музыка", emoji: "🎧"),
            DatingInterest(id: "guitar", title: "Гитара", emoji: "🎸"),
            DatingInterest(id: "singing", title: "Вокал", emoji: "🎤"),
            DatingInterest(id: "photo", title: "Фотография", emoji: "📷"),
            DatingInterest(id: "drawing", title: "Рисование", emoji: "✏️"),
            DatingInterest(id: "writing", title: "Тексты", emoji: "📝"),
            DatingInterest(id: "theatre", title: "Театр", emoji: "🎭"),
            DatingInterest(id: "dance", title: "Танцы", emoji: "🪩"),
            DatingInterest(id: "video", title: "Видеомонтаж", emoji: "🎬"),
            DatingInterest(id: "crafts", title: "Рукоделие", emoji: "🧶"),
        ]),
        InterestGroup(id: "sport", title: "Спорт", interests: [
            DatingInterest(id: "gym", title: "Зал", emoji: "🏋️"),
            DatingInterest(id: "running", title: "Бег", emoji: "🏃"),
            DatingInterest(id: "football", title: "Футбол", emoji: "⚽️"),
            DatingInterest(id: "basketball", title: "Баскетбол", emoji: "🏀"),
            DatingInterest(id: "volleyball", title: "Волейбол", emoji: "🏐"),
            DatingInterest(id: "swimming", title: "Плавание", emoji: "🏊"),
            DatingInterest(id: "climbing", title: "Скалолазание", emoji: "🧗"),
            DatingInterest(id: "cycling", title: "Велосипед", emoji: "🚲"),
            DatingInterest(id: "yoga", title: "Йога", emoji: "🧘"),
            DatingInterest(id: "esports", title: "Киберспорт", emoji: "🏆"),
            DatingInterest(id: "snow", title: "Сноуборд и лыжи", emoji: "🏂"),
            DatingInterest(id: "martial_arts", title: "Единоборства", emoji: "🥊"),
            DatingInterest(id: "table_tennis", title: "Настольный теннис", emoji: "🏓"),
        ]),
        InterestGroup(id: "city", title: "Город", interests: [
            DatingInterest(id: "walks", title: "Прогулки", emoji: "🚶"),
            DatingInterest(id: "coffee", title: "Кофейни", emoji: "☕️"),
            DatingInterest(id: "museums", title: "Музеи", emoji: "🏛️"),
            DatingInterest(id: "concerts", title: "Концерты", emoji: "🎶"),
            DatingInterest(id: "standup", title: "Стендап", emoji: "🎙️"),
            DatingInterest(id: "bars", title: "Бары", emoji: "🍸"),
            DatingInterest(id: "rooftops", title: "Крыши", emoji: "🌇"),
            DatingInterest(id: "parties", title: "Вечеринки", emoji: "🎉"),
            DatingInterest(id: "food", title: "Еда", emoji: "🍜"),
            DatingInterest(id: "quizzes", title: "Квизы", emoji: "🧩"),
        ]),
        InterestGroup(id: "home", title: "Дома", interests: [
            DatingInterest(id: "movies", title: "Кино", emoji: "🍿"),
            DatingInterest(id: "series", title: "Сериалы", emoji: "📺"),
            DatingInterest(id: "anime", title: "Аниме", emoji: "🌸"),
            DatingInterest(id: "books", title: "Книги", emoji: "📚"),
            DatingInterest(id: "boardgames", title: "Настолки", emoji: "🎲"),
            DatingInterest(id: "videogames", title: "Видеоигры", emoji: "👾"),
            DatingInterest(id: "cooking", title: "Готовка", emoji: "🍳"),
            DatingInterest(id: "plants", title: "Растения", emoji: "🪴"),
            DatingInterest(id: "cats", title: "Коты", emoji: "🐈"),
            DatingInterest(id: "dogs", title: "Собаки", emoji: "🐕"),
        ]),
        InterestGroup(id: "mind", title: "Остальное", interests: [
            DatingInterest(id: "travel", title: "Путешествия", emoji: "✈️"),
            DatingInterest(id: "hiking", title: "Походы", emoji: "🏕️"),
            DatingInterest(id: "languages", title: "Языки", emoji: "🗣️"),
            DatingInterest(id: "science", title: "Наука", emoji: "🔭"),
            DatingInterest(id: "history", title: "История", emoji: "📜"),
            DatingInterest(id: "psychology", title: "Психология", emoji: "💭"),
            DatingInterest(id: "volunteering", title: "Волонтёрство", emoji: "🤝"),
            DatingInterest(id: "startups", title: "Стартапы", emoji: "🚀"),
            DatingInterest(id: "chess", title: "Шахматы", emoji: "♟️"),
            DatingInterest(id: "cars", title: "Машины", emoji: "🏎️"),
            DatingInterest(id: "fashion", title: "Мода", emoji: "👟"),
        ]),
    ]

    static let interests: [DatingInterest] = interestGroups.flatMap(\.interests)

    private static let promptsByID = Dictionary(uniqueKeysWithValues: (prompts + retiredPrompts).map { ($0.id, $0) })
    private static let interestsByID = Dictionary(uniqueKeysWithValues: interests.map { ($0.id, $0) })

    static func prompt(_ id: String) -> DatingPrompt? { promptsByID[id] }
    static func interest(_ id: String) -> DatingInterest? { interestsByID[id] }

    static func promptText(_ id: String) -> String { promptsByID[id]?.text ?? "Ответ" }
}
