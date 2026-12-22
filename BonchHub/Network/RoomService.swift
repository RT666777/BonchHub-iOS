import Foundation

class RoomService {
    static let shared = RoomService()
    private let client = APIClient.shared
    
    private init() {}
    
    func suggestRoomPhoto(userId: String? = nil, roomName: String, fileData: Data, fileName: String, mimeType: String) async throws {
        if DemoModeStore.isEnabled {
            return
        }

        try client.validateUploadSize(fileData, limitBytes: UploadLimits.roomPhotoBytes, what: "Фотография")
        guard fileData.looksLikeSupportedImage else {
            throw APIClientError.unsupported("Поддерживаются только изображения (PNG, JPEG, HEIC, WebP, GIF).")
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let parameters: [String: Any] = [
            "user_id": resolvedUserId,
            "room_name": roomName
        ]

        try await client.performMultipartRequest(
            endpoint: "rooms/photos/suggest",
            parameters: parameters,
            fileData: fileData,
            fileName: fileName,
            mimeType: mimeType
        )
    }
    
    func fetchRoomPhotos(roomName: String) async throws -> [RoomPhotoResponse] {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.roomPhotos(roomName: roomName)
        }

        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        
        guard let encodedRoomName = roomName.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw URLError(.badURL)
        }
        let data = try await client.performRawRequest(endpoint: "rooms/\(encodedRoomName)/photos")
        return try JSONDecoder().decode([RoomPhotoResponse].self, from: data)
    }

    func fetchRoomDay(room: String, day: Date) async throws -> RoomDayResponse {
        let dateText = Formatters.makeServerDateFormatter().string(from: day)
        if DemoModeStore.isEnabled {
            return DemoDataFactory.roomDay(room: room, date: dateText)
        }

        let data = try await client.performRawRequest(
            endpoint: "rooms/day",
            queryItems: [
                URLQueryItem(name: "room", value: room),
                URLQueryItem(name: "date", value: dateText)
            ]
        )
        return try JSONDecoder().decode(RoomDayResponse.self, from: data)
    }

}
