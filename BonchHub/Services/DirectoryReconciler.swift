import Foundation

nonisolated enum DirectoryReconciler {
    static func merged<Row>(
        current: [Row],
        fetched: [Row],
        id: (Row) -> String,
        reachesEnd: Bool
    ) -> [Row] {
        var merged: [Row] = []
        merged.reserveCapacity(current.count + fetched.count)
        var seen = Set<String>()
        seen.reserveCapacity(current.count + fetched.count)

        for row in fetched where seen.insert(id(row)).inserted {
            merged.append(row)
        }

        guard !reachesEnd else { return merged }

        let tailStart = current.lastIndex(where: { seen.contains(id($0)) })
            .map { $0 + 1 } ?? current.startIndex

        for row in current[tailStart...] where seen.insert(id(row)).inserted {
            merged.append(row)
        }

        return merged
    }
}
