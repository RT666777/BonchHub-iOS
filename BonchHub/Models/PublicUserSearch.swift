import Foundation

nonisolated enum DirectorySearchMatch: Equatable {
    case name
    case username
}

extension PublicUserResponse {
    func directorySearchMatch(_ query: String) -> DirectorySearchMatch? {
        let nameQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nameQuery.isEmpty else { return nil }

        func contains(_ value: String, _ needle: String) -> Bool {
            value.range(of: needle, options: .caseInsensitive) != nil
        }

        if contains(firstName, nameQuery) || contains(lastName, nameQuery) {
            return .name
        }

        let usernameQuery = Username.normalized(nameQuery)
        if !usernameQuery.isEmpty, let username, contains(username, usernameQuery) {
            return .username
        }
        return nil
    }
}
