import SwiftUI

nonisolated struct OnboardingPage: Hashable {
    let title: String
    let subtitle: String
    let screenshotName: String
    let zoomScale: CGFloat
    let zoomAnchor: UnitPoint
    let symbolName: String
    let accent: OnboardingAccent

    init(
        title: String,
        subtitle: String,
        screenshotName: String,
        symbolName: String,
        accent: OnboardingAccent,
        zoomScale: CGFloat = 1,
        zoomAnchor: UnitPoint = .center
    ) {
        self.title = title
        self.subtitle = subtitle
        self.screenshotName = screenshotName
        self.symbolName = symbolName
        self.accent = accent
        self.zoomScale = zoomScale
        self.zoomAnchor = zoomAnchor
    }
}

nonisolated enum OnboardingAccent: Hashable {
    case blue, mint, orange, pink, purple, red, teal, yellow
}

nonisolated struct OnboardingIntroPage: Hashable {
    let versionTitle: String
    let title: String
    let subtitle: String
    let continueTitle: String
    let notes: [OnboardingIntroNote]
}

nonisolated struct OnboardingIntroNote: Hashable {
    let symbolName: String
    let accent: OnboardingAccent
    let title: String
    let text: String
}

nonisolated struct OnboardingProfileSetupPage: Hashable {
    let title: String
    let subtitle: String
    let zoomScale: CGFloat
    let zoomAnchor: UnitPoint
    let saveTitle: String
    let skipTitle: String
    let proposesPublicProfile: Bool
}

nonisolated struct OnboardingSettingsPage: Hashable {
    let title: String
    let zoomScale: CGFloat
    let zoomAnchor: UnitPoint
    let saveTitle: String
}

nonisolated struct OnboardingRelease: Hashable {
    let releaseKey: String
    let intro: OnboardingIntroPage?
    let pages: [OnboardingPage]
    let profileSetup: OnboardingProfileSetupPage?
    let settings: OnboardingSettingsPage?
    let continueTitle: String
    let finishTitle: String
}

nonisolated extension OnboardingRelease {
    static let current = OnboardingRelease(
        releaseKey: "5",
        intro: OnboardingIntroPage(
            versionTitle: "Версия",
            title: "Что нового в Bonch Hub",
            subtitle: "Коротко о том, что появилось в этой версии.",
            continueTitle: "Посмотреть",
            notes: [
                OnboardingIntroNote(
                    symbolName: "heart.fill",
                    accent: .pink,
                    title: "Всё бесплатно",
                    text: "Подписок и платных функций в приложении нет."
                ),
                OnboardingIntroNote(
                    symbolName: "hammer.fill",
                    accent: .orange,
                    title: "Нашли ошибку?",
                    text: "Напишите через «Предложить улучшение» в профиле — исправим."
                )
            ]
        ),
        pages: datingPages + [
            OnboardingPage(
                title: "Группа",
                subtitle: "Задания и объявления от старосты. Предложить задание может любой из группы.",
                screenshotName: "OnboardingGroup",
                symbolName: "megaphone.fill",
                accent: .purple,
                zoomScale: 1.4,
                zoomAnchor: UnitPoint(x: 0.5, y: 0.1)
            ),
            OnboardingPage(
                title: "Групповые чаты",
                subtitle: "Один чат на всю группу или на команду по курсовой.",
                screenshotName: "OnboardingGroupChat",
                symbolName: "bubble.left.and.bubble.right.fill",
                accent: .blue
            ),
            OnboardingPage(
                title: "Скрытые пары",
                subtitle: "Зажмите пару в расписании и скройте: одну, все лекции или предмет целиком.",
                screenshotName: "OnboardingHiddenLessons",
                symbolName: "eye.slash.fill",
                accent: .orange,
                zoomScale: 1.3,
                zoomAnchor: UnitPoint(x: 0.5, y: 0.1)
            ),
            OnboardingPage(
                title: "Календарь",
                subtitle: "Пары группы в Календаре iPhone, обновляются сами. Включить — в профиле.",
                screenshotName: "OnboardingCalendar",
                symbolName: "calendar",
                accent: .red,
                zoomScale: 1.3,
                zoomAnchor: UnitPoint(x: 0.5, y: 0.1)
            ),
            OnboardingPage(
                title: "Средний балл",
                subtitle: "В дневнике — средний балл и сколько каких оценок. По каждому предмету тоже.",
                screenshotName: "OnboardingDiary",
                symbolName: "chart.bar.fill",
                accent: .mint,
                zoomScale: 1.4,
                zoomAnchor: UnitPoint(x: 0.5, y: 0.1)
            )
        ],
        profileSetup: nil,
        settings: .quickSettings,
        continueTitle: "Далее",
        finishTitle: "Начать"
    )

    private static var datingPages: [OnboardingPage] {
        [
            OnboardingPage(
                title: "Знакомства",
                subtitle: "Анкеты студентов для дружбы, учёбы и отношений. Раздел в меню, с 18 лет.",
                screenshotName: "OnboardingDating",
                symbolName: "heart.fill",
                accent: .pink
            )
        ]
    }
}

nonisolated extension OnboardingProfileSetupPage {
    static let quickProfile = OnboardingProfileSetupPage(
        title: "Ваш профиль",
        subtitle: "Так вас увидят другие студенты. Поменять можно в любой момент в профиле.",
        zoomScale: 1.45,
        zoomAnchor: UnitPoint(x: 0.5, y: 0.08),
        saveTitle: "Сохранить и начать",
        skipTitle: "Пропустить",
        proposesPublicProfile: true
    )
}

nonisolated extension OnboardingSettingsPage {
    static let quickSettings = OnboardingSettingsPage(
        title: "Пара настроек",
        zoomScale: 1.45,
        zoomAnchor: UnitPoint(x: 0.5, y: 1),
        saveTitle: "Сохранить"
    )
}
