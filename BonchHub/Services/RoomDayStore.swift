import Foundation

@MainActor
final class RoomDayStore {
    static let shared = RoomDayStore()

    private static let freshness: TimeInterval = 3 * 60
    private static let maxEntries = 40

    private struct Key: Hashable {
        let room: String
        let day: Date
    }

    private let calendar = Calendar.currentRu
    private var entries: [Key: (savedAt: Date, day: RoomDay)] = [:]
    private var inFlight: [Key: Task<RoomDay, Error>] = [:]

    private init() {}

    func cached(room: String, day: Date) -> RoomDay? {
        entries[key(room: room, day: day)]?.day
    }

    func load(room: String, day: Date, forceRefresh: Bool = false) async throws -> RoomDay {
        let key = key(room: room, day: day)
        if !forceRefresh, let entry = entries[key], Date().timeIntervalSince(entry.savedAt) < Self.freshness {
            return entry.day
        }
        if let running = inFlight[key] {
            return try await running.value
        }

        let calendar = calendar
        let requestedRoom = room.formattedRoom
        let task = Task<RoomDay, Error> {
            let response = try await RoomService.shared.fetchRoomDay(room: requestedRoom, day: key.day)
            guard let parsed = RoomDay.make(from: response, calendar: calendar) else {
                throw URLError(.cannotParseResponse)
            }
            return parsed
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }

        let fresh = try await task.value
        entries[key] = (Date(), fresh)
        if entries.count > Self.maxEntries,
           let oldest = entries.min(by: { $0.value.savedAt < $1.value.savedAt })?.key {
            entries[oldest] = nil
        }
        return fresh
    }

    private func key(room: String, day: Date) -> Key {
        Key(room: room.formattedRoom.lowercased(), day: calendar.startOfDay(for: day))
    }
}
