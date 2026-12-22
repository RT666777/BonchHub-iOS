import Foundation

struct ServerStatusResponse: Decodable {
    let apiServer: APIServerStatus
    let sutRu: WebsiteStatus
    let lkSutRu: WebsiteStatus
    
    enum CodingKeys: String, CodingKey {
        case apiServer = "api_server"
        case sutRu = "sut.ru"
        case lkSutRu = "lk.sut.ru"
    }
}

struct APIServerStatus: Decodable {
    let status: String
    var message: String? = nil
}

struct WebsiteStatus: Decodable {
    let status: String
    let statusCode: Int?
    var reason: String? = nil
    var message: String? = nil

    enum CodingKeys: String, CodingKey {
        case status
        case statusCode = "status_code"
        case reason
        case message
    }

    var health: ServiceHealth {
        ServiceHealth(status: status, reason: reason)
    }
}

enum ServiceHealth: Equatable {
    case online
    case delayed
    case down
    case unknown

    init(status: String, reason: String? = nil) {
        switch status.lowercased() {
        case "online":
            self = reason?.lowercased() == "busy" ? .delayed : .online
        case "degraded":
            self = .delayed
        case "unknown":
            self = .unknown
        default:
            self = .down
        }
    }
}

struct AppPresenceResponse: Decodable {
    let onlineDevices: Int
    let heartbeatIntervalSeconds: Int
}

struct AppStatsResponse: Decodable {
    let uniqueInstallations: Int
    let registeredUsers: Int
    let averageDailyUsers: Double?
    let averageWeeklyUsers: Double?
    let onlineUsers: Int
    let dailyWindowDays: Int
    let weeklyWindowWeeks: Int
    let dailySampleDays: Int
    let weeklySampleWeeks: Int
}
