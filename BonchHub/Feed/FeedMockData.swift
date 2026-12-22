import UIKit

@MainActor
enum FeedMockData {
    static let myGroup = "ИКБ-31"

    static var myUserID: String {
        APIClient.shared.authenticatedUserId ?? DemoModeStore.reviewUserId
    }

    static func me(profile: PublicUserResponse? = nil) -> FeedAuthor {
        let name = profile.map { "\($0.firstName) \($0.lastName)".trimmingCharacters(in: .whitespaces) } ?? ""
        return FeedAuthor(
            id: myUserID,
            name: name.isEmpty ? "Вы" : name,
            username: profile?.username,
            avatarURL: profile?.avatar_url,
            group: myGroup,
            isOfficial: false,
            profile: nil
        )
    }

    private static func student(_ userID: String, group: String) -> FeedAuthor {
        let profile = DemoDataFactory.publicUsers.first { $0.userId == userID }
        return FeedAuthor(
            id: userID,
            name: profile.map { "\($0.firstName) \($0.lastName)" } ?? userID,
            username: profile?.username,
            avatarURL: profile?.avatar_url,
            group: group,
            isOfficial: false,
            profile: profile.map(PublicProfileRoute.init(user:))
        )
    }

    private static func community(_ id: String, _ name: String, username: String) -> FeedAuthor {
        FeedAuthor(id: id, name: name, username: username, avatarURL: nil, group: nil, isOfficial: true, profile: nil)
    }

    static let alexey = student("demo-user-1", group: myGroup)
    static let maria = student("demo-user-2", group: myGroup)
    static let igor = student("demo-user-3", group: "ИКТ-22")
    static let sofia = student("demo-user-4", group: "РТ-21")
    static let daniil = student("demo-user-5", group: myGroup)
    static let council = community("feed-council", "Студсовет", username: "studsovet")
    static let itClub = community("feed-itclub", "IT-клуб", username: "itclub")
    static let union = community("feed-profkom", "Профком", username: "profkom")

    static let followed: Set<String> = [council.id, itClub.id, maria.id]

    static let lessons: [FeedLessonRef] = [
        FeedLessonRef(subject: "Математический анализ", kind: "Лекция", when: "пн, 2-я пара", room: "512/1"),
        FeedLessonRef(subject: "Операционные системы", kind: "Практика", when: "вт, 3-я пара", room: "334/2"),
        FeedLessonRef(subject: "Физика", kind: "Лабораторная", when: "ср, 1-я пара", room: "220/1"),
        FeedLessonRef(subject: "Английский язык", kind: "Практика", when: "чт, 4-я пара", room: "618/1")
    ]

    private static func ago(minutes: Double) -> Date {
        Date.now.addingTimeInterval(-minutes * 60)
    }

    private static func reactions(_ pairs: [(String, Int)]) -> ReactionSummary {
        ReactionSummary(
            counts: pairs.map { ReactionCount(emoji: $0.0, count: $0.1) },
            mine: nil,
            version: 1,
            isMineKnown: true
        )
    }

    private static func photos(_ postID: Int, _ specs: [(String, UIColor)]) -> [PostPhoto] {
        specs.enumerated().compactMap { index, spec in
            DemoPostPhotos.rendered(id: postID * 10 + index, symbol: spec.0, tint: spec.1, portrait: specs.count == 1)
        }
    }

    static func posts() -> [FeedPost] {
        [
            FeedPost(
                id: 1,
                author: maria,
                createdAt: ago(minutes: 62),
                body: "Во сколько удобнее консультация по ОС перед экзаменом? Преподаватель сказал выбрать самим",
                poll: FeedPoll(
                    options: [
                        .init(id: 0, title: "После 4-й пары", votes: 33),
                        .init(id: 1, title: "В субботу утром", votes: 21),
                        .init(id: 2, title: "Онлайн вечером", votes: 9)
                    ],
                    closesAt: ago(minutes: -3 * 24 * 60)
                ),
                lesson: lessons[1],
                reactions: reactions([("👍", 14), ("🔥", 3)]),
                views: 310,
                replies: [
                    FeedReply(id: 101, author: daniil, body: "После пар, в субботу не могу никак", createdAt: ago(minutes: 50), reactions: reactions([("👍", 9)])),
                    FeedReply(id: 102, author: alexey, body: "Суббота, я в будни работаю", createdAt: ago(minutes: 41), reactions: reactions([("👍", 4)]), children: [
                        FeedReply(id: 103, author: maria, body: "Учту, спрошу, можно ли записать на видео", createdAt: ago(minutes: 30), reactions: reactions([("🙏", 2)]))
                    ]),
                    FeedReply(id: 104, author: igor, body: "А можно онлайн?", createdAt: ago(minutes: 20))
                ],
                audience: .group
            ),
            FeedPost(
                id: 2,
                author: council,
                createdAt: ago(minutes: 125),
                body: "Посвят первокурсников прошёл! Спасибо всем, кто пришёл в актовый зал. Остальные фото — в альбоме сообщества.",
                photos: photos(2, [("music.mic", .systemBlue), ("sparkles", .systemOrange), ("theatermasks.fill", .systemGreen), ("party.popper.fill", .systemPurple)]),
                reactions: reactions([("❤️", 96), ("🔥", 41), ("🎓", 11)]),
                views: 1240,
                replies: [
                    FeedReply(id: 201, author: sofia, body: "Когда следующий? Хочу на сцену", createdAt: ago(minutes: 70), reactions: reactions([("❤️", 12)]), children: [
                        FeedReply(id: 202, author: council, body: "Весной, анонс будет здесь", createdAt: ago(minutes: 40), reactions: reactions([("👍", 8)])),
                        FeedReply(id: 203, author: sofia, body: "Жду!", createdAt: ago(minutes: 35)),
                        FeedReply(id: 204, author: igor, body: "Тоже хочу, давай вместе номер?", createdAt: ago(minutes: 33),
                                  replyTo: .init(replyID: 201, author: sofia)),
                        FeedReply(id: 205, author: daniil, body: "А весной — это до сессии или после?", createdAt: ago(minutes: 31),
                                  replyTo: .init(replyID: 202, author: council)),
                        FeedReply(id: 208, author: council, body: "До сессии, в апреле", createdAt: ago(minutes: 28), reactions: reactions([("👍", 2)])),
                        FeedReply(id: 209, author: sofia, body: "Давай! Напиши мне", createdAt: ago(minutes: 25),
                                  replyTo: .init(replyID: 204, author: igor))
                    ]),
                    FeedReply(id: 206, author: igor, body: "Звук был огонь", createdAt: ago(minutes: 50), reactions: reactions([("🔥", 6)])),
                    FeedReply(id: 207, author: daniil, body: "Где посмотреть все фото?", createdAt: ago(minutes: 45), reactions: reactions([("👍", 3)]))
                ]
            ),
            FeedPost(
                id: 3,
                author: igor,
                createdAt: ago(minutes: 190),
                body: "Кто нашёл чёрный зонт после матана? Оставил на подоконнике у окна. @alexey, ты вроде последним выходил",
                lesson: lessons[0],
                reactions: reactions([("🤔", 2)]),
                views: 220,
                replies: [
                    FeedReply(id: 301, author: alexey, body: "Видел на вахте, спроси там", createdAt: ago(minutes: 150), reactions: reactions([("🙏", 7)]))
                ]
            ),
            FeedPost(
                id: 4,
                author: itClub,
                createdAt: ago(minutes: 300),
                body: "48 часов, 22 команды, 3 кейса от партнёров. Поздравляем «Нулевой указатель» с первым местом на хакатоне!\n\nРазбор кейсов — sut.ru/news",
                photos: photos(4, [("trophy.fill", .systemIndigo), ("laptopcomputer", .systemTeal)]),
                reactions: reactions([("🔥", 52), ("🤯", 9), ("👍", 7)]),
                views: 2310,
                replies: [
                    FeedReply(id: 401, author: daniil, body: "Когда следующий набор в клуб?", createdAt: ago(minutes: 200), reactions: reactions([("👍", 11)]), children: [
                        FeedReply(id: 402, author: itClub, body: "В ноябре, следите за лентой", createdAt: ago(minutes: 180), reactions: reactions([("👍", 6)]))
                    ])
                ]
            ),
            FeedPost(
                id: 5,
                author: union,
                createdAt: ago(minutes: 600),
                body: "Открыта запись на материальную помощь до 1 ноября. Документы — в 128/1, с 10 до 17.",
                reactions: reactions([("🙏", 30), ("👍", 11)]),
                views: 3050,
                replyPolicy: .nobody
            ),
            FeedPost(
                id: 6,
                author: sofia,
                createdAt: ago(minutes: 1500),
                body: "Ищу пару на лабу по физике: все приборы есть, нужен второй человек на замеры",
                photos: photos(6, [("atom", .systemPink)]),
                lesson: lessons[2],
                views: 140,
                audience: .group
            )
        ]
    }

    static func incoming() -> [FeedPost] {
        [
            FeedPost(
                id: 7,
                author: alexey,
                createdAt: .now,
                body: "Столовая на 2 этаже сегодня до 19:00 — для тех, у кого пары допоздна",
                reactions: reactions([("🌭", 4)]),
                views: 18
            ),
            FeedPost(
                id: 8,
                author: daniil,
                createdAt: .now,
                body: "Кто-нибудь записал, что задали по английскому?",
                lesson: lessons[3],
                views: 9,
                audience: .group
            )
        ]
    }
}
