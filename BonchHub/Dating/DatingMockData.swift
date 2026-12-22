import Foundation

enum DatingMockData {
    struct Seed {
        var candidate: DatingRules.Candidate
        var likesMe: Bool = false
        var incoming: IncomingSeed?
    }

    enum IncomingTarget {
        case mainPhoto
        case lastPhoto
        case firstAnswer
        case lastAnswer
    }

    struct IncomingSeed {
        let target: IncomingTarget
        let comment: String?
        let hoursAgo: Double
    }

    static func artURL(_ key: String, symbol: String, hue: Int, initial: String? = nil) -> URL {
        var components = URLComponents()
        components.scheme = DatingDemoArt.scheme
        components.host = "art"
        components.path = "/\(key)"
        var items = [URLQueryItem(name: "s", value: symbol), URLQueryItem(name: "h", value: String(hue))]
        if let initial { items.append(URLQueryItem(name: "t", value: initial)) }
        components.queryItems = items
        return components.url ?? URL(fileURLWithPath: "/")
    }

    private static func profile(
        _ id: String,
        _ name: String,
        age: Int,
        modes: [DatingMode],
        gender: DatingGender,
        audience: DatingAudience? = nil,
        hue: Int,
        symbols: [String],
        about: String = "",
        answers: [(String, String)] = [],
        interests: [String] = [],
        faculty: String? = nil,
        course: Int? = nil,
        verified: Bool = false,
        group: String? = nil,
        hides: Bool = false
    ) -> DatingRules.Candidate {
        var photos = [DatingPhoto(id: "\(id)-0", url: artURL("\(id)-0", symbol: "person.fill", hue: hue, initial: String(name.prefix(1))))]
        for (index, symbol) in symbols.enumerated() {
            let key = "\(id)-\(index + 1)"
            photos.append(DatingPhoto(id: key, url: artURL(key, symbol: symbol, hue: (hue + 37 * (index + 1)) % 360)))
        }
        let academic = faculty == nil && course == nil ? nil : DatingAcademic(faculty: faculty, course: course)
        return DatingRules.Candidate(
            profile: DatingProfile(
                id: id,
                firstName: name,
                age: age,
                modes: modes,
                photos: photos,
                about: about,
                answers: answers.map { DatingPromptAnswer(promptID: $0.0, answer: $0.1) },
                interestIDs: interests,
                academic: academic,
                isVerifiedStudent: verified
            ),
            gender: gender,
            audience: modes.contains(.relationship) ? (audience ?? .everyone) : nil,
            groupID: group,
            hidesFromClassmates: hides
        )
    }

    static let seeds: [Seed] = [
        Seed(candidate: profile(
            "demo-user-2", "Мария", age: 20, modes: [.relationship, .friendship], gender: .female, audience: .everyone,
            hue: 330, symbols: ["camera.fill", "cup.and.saucer.fill", "music.note"],
            about: "Снимаю на плёнку, коллекционирую кофейни на Петроградке. Ищу, с кем ходить на концерты в «Ласточку».",
            answers: [("spb_place", "Крыша на Рубинштейна в белые ночи — там видно полгорода."),
                      ("between_pairs", "На подоконнике у библиотеки, там розетка")],
            interests: ["photo", "coffee", "concerts", "walks", "museums", "parties"],
            faculty: "СЦТ", course: 2, verified: true
        ), incoming: IncomingSeed(target: .mainPhoto, comment: "Какой классный свет на фото! Это где?", hoursAgo: 2)),
        Seed(candidate: profile(
            "demo-user-5", "Даниил", age: 21, modes: [.friendship, .study], gender: .male,
            hue: 210, symbols: ["basketball.fill", "laptopcomputer"],
            about: "Пишу бэкенд на Go, по выходным — баскетбол на Ваське. Собираю команду на хакатон в декабре.",
            answers: [("team_role", "Пишет сервер в ночь перед дедлайном и всё равно успевает"),
                      ("together", "Сделаем пет-проект, который не бросим через неделю")],
            interests: ["programming", "hackathons", "basketball", "startups"],
            faculty: "ИСиТ", course: 3, verified: true
        ), likesMe: true),
        Seed(candidate: profile(
            "demo-user-4", "Софья", age: 19, modes: [.friendship], gender: .female,
            hue: 280, symbols: ["theatermasks.fill", "book.fill", "pawprint.fill"],
            about: "Играю в студенческом театре, читаю по книге в неделю и знаю всех котов на районе по именам.",
            answers: [("geek_out", "Почему «Мастер и Маргарита» — лучший роман про Москву, хотя он про всех нас"),
                      ("rewatch", "«Шрек 2». Без вариантов")],
            interests: ["theatre", "books", "cats", "writing"],
            faculty: "ЦЭУБИ", course: 1
        ), incoming: IncomingSeed(target: .firstAnswer, comment: nil, hoursAgo: 5)),
        Seed(candidate: profile(
            "demo-user-3", "Игорь", age: 22, modes: [.study], gender: .male,
            hue: 160, symbols: ["function", "antenna.radiowaves.left.and.right"],
            about: "Готовлюсь к олимпиаде по сетям. Объясняю матан так, что понимают даже гуманитарии.",
            answers: [("session_hack", "Карточки по Лейтнеру и никакого кофе после шести"),
                      ("learning", "Cisco CCNA и немного японского")],
            interests: ["networks", "science", "chess", "languages"],
            faculty: "ИКСС", course: 4, verified: true
        ), incoming: IncomingSeed(target: .lastAnswer, comment: "Тоже готовлюсь к сессии — давай вместе в библиотеке?", hoursAgo: 20)),
        Seed(candidate: profile(
            "demo-user-1", "Алексей", age: 20, modes: [.friendship, .study], gender: .male,
            hue: 25, symbols: ["guitars.fill", "mountain.2.fill"],
            about: "Играю на гитаре в группе, которая пока репетирует в гараже. Летом — походы по Карелии.",
            answers: [("perfect_day", "Утром скалодром, вечером квартирник у друзей")],
            interests: ["guitar", "hiking", "climbing", "concerts"],
            faculty: "РТС", course: 2
        ), incoming: IncomingSeed(target: .lastPhoto, comment: nil, hoursAgo: 30)),

        Seed(candidate: profile(
            "dating-demo-polina", "Полина", age: 19, modes: [.relationship, .friendship], gender: .female, audience: .men,
            hue: 350, symbols: ["paintpalette.fill", "leaf.fill", "sun.max.fill"],
            about: "Рисую скетчи в метро и потом дорисовываю людям крылья.",
            answers: [("worst_pair", "Матан в 8:00 по понедельникам"),
                      ("two_truths", "Была на Байкале зимой. Умею свистеть двумя пальцами. Люблю дождь.")],
            interests: ["drawing", "plants", "walks", "anime", "coffee"],
            faculty: "СЦТ", course: 1, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-artem", "Артём", age: 23, modes: [.relationship], gender: .male, audience: .women,
            hue: 200, symbols: ["bicycle", "film.fill"],
            about: "Езжу на работу на велосипеде круглый год. Да, и зимой тоже.",
            answers: [("unpopular", "Шаверма на Сенной лучше, чем в любом ресторане"),
                      ("food_near", "Шаверма у метро, если очередь не до угла")],
            interests: ["cycling", "movies", "food", "startups"],
            faculty: "ИКСС", course: 4, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-vika", "Вика", age: 21, modes: [.friendship, .study], gender: .female,
            hue: 45, symbols: ["figure.run", "gamecontroller.fill"],
            about: "Бегаю по набережной, играю в Valorant и ищу людей на «Что? Где? Когда?» по средам.",
            answers: [("together", "Соберём команду на квиз и наконец займём первое место")],
            interests: ["running", "videogames", "quizzes", "esports"],
            faculty: "ИСиТ", course: 3
        )),
        Seed(candidate: profile(
            "dating-demo-nikita", "Никита", age: 20, modes: [.relationship, .friendship], gender: .male, audience: .women,
            hue: 260, symbols: ["airplane", "fork.knife", "moon.stars.fill"],
            about: "Учу корейский, готовлю рамен лучше, чем в Муракамисе, мечтаю съездить в Сеул.",
            answers: [("travel", "Сеул, а по дороге — Владивосток"),
                      ("never", "Никогда не откажусь от ночной прогулки по Невскому")],
            interests: ["languages", "cooking", "travel", "anime", "series"],
            faculty: "ЦЭУБИ", course: 2, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-alina", "Алина", age: 22, modes: [.relationship], gender: .female, audience: .men,
            hue: 10, symbols: ["figure.dance", "music.mic", "sparkles"],
            about: "Танцую хай-хилс, пою в караоке громче всех. Работаю SMM-щицей.",
            answers: [("last_search", "как отстирать кофе с белой футболки"),
                      ("stipend", "Кофе. Вся стипендия уходит на кофе")],
            interests: ["dance", "singing", "bars", "coffee"],
            faculty: "СЦТ", course: 4
        )),
        Seed(candidate: profile(
            "dating-demo-egor", "Егор", age: 19, modes: [.study, .friendship], gender: .male,
            hue: 120, symbols: ["cpu.fill", "dice.fill"],
            about: "Паяю роботов в лаборатории на втором этаже. Зову всех на настолки по пятницам.",
            answers: [("best_pair", "Лабы по схемотехнике, когда у меня впервые всё заработало с первого раза"),
                      ("weird_fact", "Помню число пи до сотого знака, но не помню, где ключи")],
            interests: ["robotics", "boardgames", "electronics", "science"],
            faculty: "РТС", course: 1, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-kira", "Кира", age: 20, modes: [.relationship, .friendship, .study], gender: .female, audience: .everyone,
            hue: 300, symbols: ["headphones", "books.vertical.fill", "star.fill", "heart.fill"],
            about: "Делаю инди-игру про петербургские дворы. Нужен композитор и, может быть, кто-то ещё.",
            answers: [("screen_time", "Unity. Телефон не в счёт"),
                      ("song", "Кино — «Кукушка», но в версии Полины Гагариной, не судите"),
                      ("late_reason", "Перепутала корпус")],
            interests: ["gamedev", "music", "design", "books", "videogames"],
            faculty: "ИСиТ", course: 2, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-maksim", "Максим", age: 24, modes: [.friendship], gender: .male,
            hue: 190, symbols: ["figure.climbing", "tent.fill"],
            about: "Магистрант, инструктор на скалодроме. Научу не бояться высоты.",
            answers: [("perfect_day", "Выезд на скалы в Кузнечное и костёр вечером")],
            interests: ["climbing", "hiking", "travel", "gym"],
            faculty: "ИКСС", course: 5
        )),
        Seed(candidate: profile(
            "dating-demo-dasha", "Даша", age: 18, modes: [.friendship, .study], gender: .female,
            hue: 60, symbols: ["graduationcap.fill", "sun.horizon.fill"],
            about: "Первокурсница, только переехала из Мурманска. Покажите мне город!",
            answers: [("spb_place", "Пока что — общежитие на Бонч-Бруевича, но я открыта к предложениям"),
                      ("learning", "Не теряться в корпусах университета")],
            interests: ["walks", "museums", "volunteering", "psychology"],
            faculty: "ФФП", course: 1
        )),
        Seed(candidate: profile(
            "dating-demo-timur", "Тимур", age: 21, modes: [.relationship, .study], gender: .male, audience: .women,
            hue: 230, symbols: ["shield.lefthalf.filled", "car.fill"],
            about: "Кибербезопасность, CTF и старые японские машины.",
            answers: [("geek_out", "Как я взломал свой же роутер, потому что забыл пароль"),
                      ("dont_argue", "Linux или Windows")],
            interests: ["security", "cars", "hackathons", "music"],
            faculty: "ИКСС", course: 3, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-lera", "Лера", age: 23, modes: [.relationship, .friendship], gender: .female, audience: .men,
            hue: 15, symbols: ["wineglass.fill", "theatermasks.fill"],
            about: "Пишу диплом про цифровую экономику, хожу на стендапы и в Мариинку — иногда в один вечер.",
            answers: [("unpopular", "Балет — это весело, если сесть поближе"),
                      ("late_reason", "Лифт в общаге")],
            interests: ["standup", "theatre", "bars", "history"],
            faculty: "ЦЭУБИ", course: 4
        )),
        Seed(candidate: profile(
            "dating-demo-sasha", "Саша", age: 20, modes: [.friendship, .study], gender: .female,
            hue: 140, symbols: ["leaf.fill", "dog.fill"],
            about: "Волонтёрю в приюте для собак, выращиваю базилик на подоконнике общаги.",
            answers: [("worst_pair", "Физра. Я её прогуливаю, но она всё равно тяжёлая")],
            interests: ["dogs", "volunteering", "plants", "cooking"],
            faculty: "СЦТ", course: 2, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-roma", "Рома", age: 22, modes: [.relationship, .friendship], gender: .male, audience: .everyone,
            hue: 275, symbols: ["music.quarternote.3", "sparkles.tv.fill"],
            about: "Диджей на студенческих вечеринках. Знаю, что поставить, чтобы все пошли танцевать.",
            answers: [("song", "Что-нибудь из Daft Punk — сам выбери"),
                      ("together", "Устроим вечеринку в стиле нулевых")],
            interests: ["music", "concerts", "dance", "series"],
            faculty: "РТС", course: 3
        )),
        Seed(candidate: profile(
            "dating-demo-yana", "Яна", age: 19, modes: [.study], gender: .female,
            hue: 95, symbols: ["brain.head.profile", "chart.bar.fill"],
            about: "Аналитика данных и нейросети. Ищу напарника на курсовую по машинному обучению.",
            answers: [("team_role", "Делает красивые графики и презентацию в последний вечер"),
                      ("session_hack", "Помодоро по 25 минут и чай с имбирём")],
            interests: ["ai", "programming", "psychology", "books"],
            faculty: "ИСиТ", course: 2, verified: true
        )),
        Seed(candidate: profile(
            "dating-demo-gleb", "Глеб", age: 20, modes: [.friendship], gender: .male,
            hue: 175, symbols: ["soccerball", "popcorn.fill"],
            about: "Капитан футбольной команды факультета. Ищу людей на мини-футбол и киномарафоны.",
            answers: [("perfect_day", "Матч днём, потом три фильма Нолана подряд")],
            interests: ["football", "movies", "gym", "boardgames"],
            faculty: "ФФП", course: 2, group: "ИКПИ-31", hides: true
        )),
    ]
}
