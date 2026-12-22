import Foundation
import Combine

@MainActor
final class TeacherReviewsMockStore: ObservableObject {
    @Published private(set) var teachers: [TeacherProfile]
    
    init() {
        self.teachers = TeacherReviewsMockStore.seedTeachers()
    }
    
    init(teachers: [TeacherProfile]) {
        self.teachers = teachers
    }
    
    var sortedTeachers: [TeacherProfile] {
        teachers.sorted { lhs, rhs in
            lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
        }
    }
    
    func teacher(with id: TeacherProfile.ID) -> TeacherProfile? {
        teachers.first { $0.id == id }
    }
    
    private static func seedTeachers() -> [TeacherProfile] {
        let calendar = Calendar.current
        let now = Date()
        
        func daysAgo(_ value: Int) -> Date {
            calendar.date(byAdding: .day, value: -value, to: now) ?? now
        }
        
        return [
            TeacherProfile(
                id: 1,
                fullName: "Иванов Илья Игоревич",
                shortName: "Иванов И.И.",
                avatarURL: "https://i.pravatar.cc/300?img=12",
                phone: "+7 (812) 555-10-01",
                email: "ivanov.ii@example.invalid",
                department: "Кафедра программной инженерии и вычислительной техники (ПИиВТ)",
                rating: 4.7,
                reviewsCount: 3,
                reviews: [
                    TeacherReview(
                        id: 101,
                        authorName: "Мария К.",
                        rating: 5,
                        date: daysAgo(3),
                        text: "Объясняет спокойно и очень структурно. На зачёте спрашивает по делу, без сюрпризов, если ходить на пары.",
                        title: "Разработка под iOS"
                    ),
                    TeacherReview(
                        id: 102,
                        authorName: "Артём Л.",
                        rating: 4,
                        date: daysAgo(17),
                        text: "Любит аккуратный код и просит комментировать нетривиальные решения. Требовательный, но вполне справедливый.",
                        title: "Мобильная архитектура"
                    ),
                    TeacherReview(
                        id: 103,
                        authorName: "Елена С.",
                        rating: 5,
                        date: daysAgo(41),
                        text: "Хорошо помогает, если не молчать и задавать вопросы. После пар реально остаётся понимание темы.",
                        title: "SwiftUI"
                    )
                ],
                hasLoadedDetails: true,
                aiSummary: TeacherAISummary(
                    text: "Объясняет спокойно и структурно, после пар остаётся понимание темы. Требователен к аккуратному коду и комментариям к нетривиальным решениям. На зачёте спрашивает по делу, без сюрпризов, если ходить на пары.",
                    reviewsCount: 3,
                    tagsCount: 2,
                    generatedAt: daysAgo(5)
                )
            ),
            TeacherProfile(
                id: 2,
                fullName: "Кузнецова Мария Сергеевна",
                shortName: "Кузнецова М.С.",
                avatarURL: "https://i.pravatar.cc/300?img=47",
                phone: "+7 (812) 555-10-21",
                email: "kuznetsova.ms@example.invalid",
                department: "Кафедра высшей математики (ВМ)",
                rating: 4.5,
                reviewsCount: 2,
                reviews: [
                    TeacherReview(
                        id: 201,
                        authorName: "Никита П.",
                        rating: 5,
                        date: daysAgo(6),
                        text: "Очень приятная подача, много жизненных примеров. На лекциях легко конспектировать.",
                        title: "Сетевые технологии"
                    ),
                    TeacherReview(
                        id: 202,
                        authorName: "Виктория И.",
                        rating: 4,
                        date: daysAgo(25),
                        text: "Домашки объёмные, зато потом на практике гораздо проще. Лучше ничего не откладывать.",
                        title: "Компьютерные сети"
                    )
                ],
                hasLoadedDetails: true
            ),
            TeacherProfile(
                id: 3,
                fullName: "Петров Павел Павлович",
                shortName: "Петров П.П.",
                avatarURL: "https://i.pravatar.cc/300?img=15",
                phone: "+7 (812) 555-10-08",
                email: "petrov.pp@example.invalid",
                department: "Кафедра программной инженерии и вычислительной техники (ПИиВТ)",
                rating: 4.3,
                reviewsCount: 3,
                reviews: [
                    TeacherReview(
                        id: 301,
                        authorName: "Софья Д.",
                        rating: 4,
                        date: daysAgo(4),
                        text: "Практики сильные, но темп высокий. Если пропустить одну пару, дальше уже тяжело догонять.",
                        title: "Swift Concurrency"
                    ),
                    TeacherReview(
                        id: 302,
                        authorName: "Игорь М.",
                        rating: 5,
                        date: daysAgo(12),
                        text: "Очень сильный технарь. Часто показывает несколько вариантов решения и объясняет, почему один из них лучше.",
                        title: "Параллельное программирование"
                    ),
                    TeacherReview(
                        id: 303,
                        authorName: "Анонимно",
                        rating: 4,
                        date: daysAgo(33),
                        text: "Иногда быстро переключается между темами, но всегда отвечает после пары и помогает разобраться.",
                        title: "Серверная разработка"
                    )
                ],
                hasLoadedDetails: true
            ),
            TeacherProfile(
                id: 4,
                fullName: "Смирнов Дмитрий Николаевич",
                shortName: "Смирнов Д.Н.",
                avatarURL: "https://i.pravatar.cc/300?img=58",
                phone: "+7 (812) 555-10-13",
                email: "smirnov.dn@example.invalid",
                department: "Кафедра сетей связи и передачи данных (СС и ПД)",
                rating: 4.7,
                reviewsCount: 3,
                reviews: [
                    TeacherReview(
                        id: 401,
                        authorName: "Кирилл Ф.",
                        rating: 5,
                        date: daysAgo(8),
                        text: "Понравилось, что на практике разбирает типичные ошибки группы и сразу показывает, как их избежать.",
                        title: "Архитектура мобильных приложений"
                    ),
                    TeacherReview(
                        id: 402,
                        authorName: "Полина Р.",
                        rating: 5,
                        date: daysAgo(19),
                        text: "Даёт очень полезную обратную связь по проектам. Чувствуется, что ему не всё равно на результат.",
                        title: "Проектный практикум"
                    ),
                    TeacherReview(
                        id: 403,
                        authorName: "Дмитрий В.",
                        rating: 4,
                        date: daysAgo(52),
                        text: "На защитах просит аргументировать решения, но если подготовиться, всё проходит спокойно.",
                        title: "Системный дизайн"
                    )
                ],
                hasLoadedDetails: true
            ),
            TeacherProfile(
                id: 5,
                fullName: "Соколова Анна Викторовна",
                shortName: "Соколова А.В.",
                avatarURL: "https://i.pravatar.cc/300?img=32",
                phone: "+7 (812) 555-10-17",
                email: "sokolova.av@example.invalid",
                rating: 4.7,
                reviewsCount: 3,
                reviews: [
                    TeacherReview(
                        id: 501,
                        authorName: "Тимур Н.",
                        rating: 5,
                        date: daysAgo(2),
                        text: "Очень понятные критерии оценки и много внимания к UX-мелочам. После пар сразу хочется переделать интерфейс в лучшую сторону.",
                        title: "UI/UX проектирование"
                    ),
                    TeacherReview(
                        id: 502,
                        authorName: "Алина Т.",
                        rating: 4,
                        date: daysAgo(14),
                        text: "Иногда много правок по презентации, но все они по делу. Хорошо тренирует насмотренность.",
                        title: "Дизайн цифровых продуктов"
                    ),
                    TeacherReview(
                        id: 503,
                        authorName: "Григорий Е.",
                        rating: 5,
                        date: daysAgo(27),
                        text: "Нравится, что просит думать не только про красоту, но и про сценарии пользователя. Очень прикладной курс.",
                        title: "Интерфейсы"
                    )
                ],
                hasLoadedDetails: true
            )
        ]
        .map {
            $0.sanitizedReviews { key, fullText in
                TeacherReviewTextCache.saveText(fullText, forKey: key)
            }
        }
    }
}
