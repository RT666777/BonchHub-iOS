import Foundation

nonisolated enum PlaceGroup: String, CaseIterable, Codable, Hashable, Sendable {
    case food
    case restroom
    case coworking
    case library
    case classroom
    case transit
    case sport
    case student
    case studentOffice
    case lab
    case museum
    case department
    case deanery
    case administration
    case entrance
    case other

    var title: String {
        switch self {
        case .food: return "Еда"
        case .restroom: return "Туалет"
        case .coworking: return "Коворкинг"
        case .library: return "Библиотека"
        case .classroom: return "Учебная аудитория"
        case .transit: return "Лестница или лифт"
        case .sport: return "Спорт"
        case .student: return "Студенческая организация"
        case .studentOffice: return "Служба для студентов"
        case .lab: return "Лаборатория"
        case .museum: return "Музей"
        case .department: return "Кафедра"
        case .deanery: return "Деканат"
        case .administration: return "Администрация"
        case .entrance: return "Вход"
        case .other: return "Помещение"
        }
    }

    var pluralTitle: String {
        switch self {
        case .food: return "Поесть"
        case .restroom: return "Туалеты"
        case .coworking: return "Коворкинги"
        case .library: return "Библиотеки"
        case .classroom: return "Аудитории"
        case .transit: return "Лестницы и лифты"
        case .sport: return "Спорт"
        case .student: return "Студжизнь"
        case .studentOffice: return "Для студентов"
        case .lab: return "Лаборатории"
        case .museum: return "Музей"
        case .department: return "Кафедры"
        case .deanery: return "Деканаты"
        case .administration: return "Администрация"
        case .entrance: return "Вход"
        case .other: return "Помещения"
        }
    }

    var searchKeywords: [String] {
        switch self {
        case .food: return ["поесть", "еда", "столовая", "буфет", "кафе", "перекусить", "магазин"]
        case .restroom: return ["туалет", "уборная", "санузел", "wc"]
        case .coworking: return ["коворкинг", "поработать", "позаниматься"]
        case .library: return ["библиотека", "книги"]
        case .classroom: return ["аудитория", "учебная"]
        case .transit: return ["лестница", "лифт"]
        case .sport: return ["спорт", "спортзал", "физкультура"]
        case .student: return ["студсовет", "студенческий", "клуб"]
        case .studentOffice: return ["справка", "стипендия", "отдел кадров", "договор", "медпункт"]
        case .lab: return ["лаборатория", "нии"]
        case .museum: return ["музей"]
        case .department: return ["кафедра"]
        case .deanery: return ["деканат", "факультет", "институт"]
        case .administration: return ["отдел", "управление", "ректорат"]
        case .entrance: return ["вход", "выход", "проходная", "турникет"]
        case .other: return []
        }
    }
}
