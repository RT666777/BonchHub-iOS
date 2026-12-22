import Foundation

final class AnnouncementService {
    private let client = APIClient.shared
    private let demoReadIdsKey = DemoModeStore.readAnnouncementIdsKey

    func fetchUnread() async throws -> [Announcement] {
        if DemoModeStore.isEnabled {
            let readIds = Set(UserDefaults.standard.array(forKey: demoReadIdsKey) as? [Int] ?? [])
            return DemoDataFactory.announcements.filter { !readIds.contains($0.id) }
        }

        let response: [Announcement] = try await client.performRequest(
            endpoint: "announcements/list",
            body: ListAnnouncementsRequest()
        )
        return response
    }

    func markRead(ids: [Int]) async throws {
        guard !ids.isEmpty else { return }
        if DemoModeStore.isEnabled {
            let existing = UserDefaults.standard.array(forKey: demoReadIdsKey) as? [Int] ?? []
            let updated = Array(Set(existing).union(ids))
            UserDefaults.standard.set(updated, forKey: demoReadIdsKey)
            return
        }

        let body = MarkAnnouncementsReadRequest(announcement_ids: ids)
        try await client.performRequestWithoutResponse(
            endpoint: "announcements/mark_read",
            body: body
        )
    }

}
