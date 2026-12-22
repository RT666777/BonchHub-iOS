import Foundation

@MainActor
enum PreferencesDefaultsAdapter {
    static let bools = ["haptics": "isHapticsEnabled", "animations": "isAnimationsEnabled", "feedTab": "isFeedInTabBar", "semesterByDeadline": "semesterProgressSortsByDeadline", "tasks.completedExpanded": "tasksCompletedExpanded"]
    static let strings = ["scheduleLayout": "scheduleLayout", "navigator.campus": "navigator.campus", "ios.teachersScope": "teachersDirectoryScope"]
    static func group(_ g: GroupResponse) -> PreferenceValue {
        .object(["id": .string(g.group_id), "name": .string(g.group_name)])
    }
    static func decodeGroup(_ v: PreferenceValue?) -> GroupResponse? {
        guard case .object(let o) = v, let id = o["id"]?.string, let name = o["name"]?.string else { return nil }
        return GroupResponse(group_name: name, group_id: id)
    }
    static func read(_ d: UserDefaults) -> [String: PreferenceValue] {
        var result: [String: PreferenceValue] = [:]
        for (wire, key) in bools where d.object(forKey: key) != nil { result[wire] = .bool(d.bool(forKey: key)) }
        for (wire, key) in strings { if let s = d.string(forKey: key) { result[wire] = .string(s) } }
        if let order = d.string(forKey: "tabBarOrder") { result["ios.tabOrder"] = .array(order.split(separator: ",").map { .string(String($0)) }) }
        if let id = d.string(forKey: "selectedGroupId"), let name = d.string(forKey: "selectedGroupName") {
            result["selectedGroup"] = .object(["id": .string(id), "name": .string(name)])
        }
        for key in ["recentGroups", "favoriteGroups", "comparedGroups"] {
            guard let data = d.data(forKey: key), let groups = try? JSONDecoder().decode([GroupResponse].self, from: data) else { continue }
            if key != "favoriteGroups" { result[key] = .array(groups.prefix(10).map(group)) }
            else {
                result["favoriteGroupsOrder"] = .array(groups.map { .string($0.group_id) })
                for g in groups { result["favoriteGroups/" + g.group_id] = group(g) }
            }
        }
        if let ids = d.stringArray(forKey: "navigator.recentPlaces") { result["navigator.recents"] = .array(ids.prefix(12).map { .string($0) }) }
        for id in d.stringArray(forKey: "navigator.favoritePlaces") ?? [] { result["favoritePlaces/" + id] = .bool(true) }
        if let data = d.data(forKey: "navigator.routeOptions"), let options = try? JSONDecoder().decode(RouteOptions.self, from: data) {
            result["navigator.mode"] = .string(options.mode.rawValue)
            result["navigator.avoidsOutdoor"] = .bool(options.avoidsOutdoor)
        }
        if let ids = d.stringArray(forKey: "navigator.favoritePlaces") { result["favoritePlacesOrder"] = .array(ids.map { .string($0) }) }
        if let ids = d.stringArray(forKey: "comparedGroupsHidden") { result["hiddenComparedGroups"] = .array(ids.map { .string($0) }) }
        if let data = d.data(forKey: "tasksListOptions"), let options = try? JSONDecoder().decode(TaskListOptions.self, from: data) {
            result["tasks.grouping"] = .string(options.grouping.rawValue)
            result["tasks.showsCompleted"] = .bool(options.showsCompleted)
            result["tasks.onlyLessons"] = .bool(options.onlyLessonTasks)
        }
        return result
    }
    static func write(_ values: [String: PreferenceValue], _ d: UserDefaults) {
        for (wire, key) in bools {
            if case .bool(let b) = values[wire] { d.set(b, forKey: key) } else { d.removeObject(forKey: key) }
        }
        for (wire, key) in strings {
            if let s = values[wire]?.string { d.set(s, forKey: key) } else { d.removeObject(forKey: key) }
        }
        if let order = values["ios.tabOrder"] { d.set(order.array.compactMap(\.string).joined(separator: ","), forKey: "tabBarOrder") }
        else { d.removeObject(forKey: "tabBarOrder") }
        if let g = decodeGroup(values["selectedGroup"]) {
            d.set(g.group_id, forKey: "selectedGroupId"); d.set(g.group_name, forKey: "selectedGroupName")
        } else {
            d.removeObject(forKey: "selectedGroupId"); d.removeObject(forKey: "selectedGroupName")
        }
        func ordered(_ prefix: String, _ order: String) -> [String] {
            let keys = values.keys.filter { $0.hasPrefix(prefix) }
            let ids = (values[order]?.array.compactMap(\.string) ?? []).map { prefix + $0 }.filter { keys.contains($0) }
            var seen = Set<String>()
            return (ids + keys.sorted()).filter { seen.insert($0).inserted }
        }
        let favorites = ordered("favoriteGroups/", "favoriteGroupsOrder").compactMap { decodeGroup(values[$0]) }
        let recents = values["recentGroups"]?.array.compactMap { decodeGroup($0) } ?? []
        for (key, groups) in [("favoriteGroups", favorites), ("recentGroups", recents), ("comparedGroups", values["comparedGroups"]?.array.compactMap { decodeGroup($0) } ?? [])] {
            if let data = try? JSONEncoder().encode(groups) { d.set(data, forKey: key) }
        }
        d.set(values["navigator.recents"]?.array.compactMap(\.string) ?? [], forKey: "navigator.recentPlaces")
        d.set(ordered("favoritePlaces/", "favoritePlacesOrder").filter { values[$0] == .bool(true) }.map { String($0.dropFirst("favoritePlaces/".count)) }, forKey: "navigator.favoritePlaces")
        d.set(values["hiddenComparedGroups"]?.array.compactMap(\.string) ?? [], forKey: "comparedGroupsHidden")
        var taskOptions = TaskListOptions()
        if let raw = values["tasks.grouping"]?.string, let grouping = TaskListOptions.Grouping(rawValue: raw) { taskOptions.grouping = grouping }
        if case .bool(let b) = values["tasks.showsCompleted"] { taskOptions.showsCompleted = b }
        if case .bool(let b) = values["tasks.onlyLessons"] { taskOptions.onlyLessonTasks = b }
        if let data = try? JSONEncoder().encode(taskOptions) { d.set(data, forKey: "tasksListOptions") }
        var options = RouteOptions()
        if let raw = values["navigator.mode"]?.string, let mode = RouteOptions.Mode(rawValue: raw) { options.mode = mode }
        if case .bool(let b) = values["navigator.avoidsOutdoor"] { options.avoidsOutdoor = b }
        if let data = try? JSONEncoder().encode(options) { d.set(data, forKey: "navigator.routeOptions") }
    }
}
