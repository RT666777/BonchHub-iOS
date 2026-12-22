import Foundation

struct RoomPhotoResponse: Codable, Identifiable {
    let id: Int
    let room_name: String
    let user_id: String
    let photo_url: String
    let status: String
    let created_at: String
}

