import Foundation
import CoreGraphics

enum TabOrder {
    static let storageKey = "tabBarOrder"

    static let defaultOrder: [AppTab] = [.menu, .feed, .messages, .schedule, .profile]

    static func decode(_ stored: String) -> [AppTab] {
        var order: [AppTab] = []
        for name in stored.split(separator: ",") {
            guard let tab = AppTab(storageName: String(name)), !order.contains(tab) else { continue }
            order.append(tab)
        }
        for (index, tab) in defaultOrder.enumerated() where !order.contains(tab) {
            let previous = index > 0 ? order.firstIndex(of: defaultOrder[index - 1]) : nil
            order.insert(tab, at: previous.map { $0 + 1 } ?? 0)
        }
        return order
    }

    static func encode(_ order: [AppTab]) -> String {
        order.map(\.storageName).joined(separator: ",")
    }

    static func order(
        _ full: [AppTab],
        movingVisible visible: [AppTab],
        from: Int,
        to: Int
    ) -> [AppTab] {
        let moved = visible.moved(from: from, to: to)
        var next = moved.makeIterator()
        return full.map { tab in
            visible.contains(tab) ? (next.next() ?? tab) : tab
        }
    }
}

extension AppTab {
    var title: String {
        switch self {
        case .menu: return "Меню"
        case .messages: return "Чаты"
        case .schedule: return "Занятия"
        case .profile: return "Профиль"
        case .feed: return "Лента"
        }
    }

    var systemImage: String {
        switch self {
        case .menu: return "books.vertical.fill"
        case .messages: return "message.fill"
        case .schedule: return "calendar"
        case .profile: return "person.circle.fill"
        case .feed: return "newspaper.fill"
        }
    }

    var storageName: String {
        switch self {
        case .menu: return "menu"
        case .messages: return "messages"
        case .schedule: return "schedule"
        case .profile: return "profile"
        case .feed: return "feed"
        }
    }

    init?(storageName: String) {
        guard let tab = TabOrder.defaultOrder.first(where: { $0.storageName == storageName }) else {
            return nil
        }
        self = tab
    }
}

extension Array {
    func moved(from: Int, to: Int) -> [Element] {
        guard from != to, indices.contains(from), indices.contains(to) else { return self }
        var result = self
        let element = result.remove(at: from)
        result.insert(element, at: to)
        return result
    }
}

struct TabSlots {
    let centers: [CGFloat]

    func target(from: Int, offset: CGFloat) -> Int {
        guard centers.indices.contains(from) else { return from }
        let position = clamped(centers[from] + offset)
        var best = 0
        for index in centers.indices where abs(centers[index] - position) < abs(centers[best] - position) {
            best = index
        }
        return best
    }

    func clamped(_ position: CGFloat) -> CGFloat {
        guard let first = centers.first, let last = centers.last else { return position }
        return min(max(position, first), last)
    }
}
