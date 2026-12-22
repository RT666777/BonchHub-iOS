import Foundation

final class AppEntryService {
    static let shared = AppEntryService()

    private let client = APIClient.shared
    private let platform = "ios"

    private init() {}

    func trackAppEntry(userId: String? = nil) async {
        if DemoModeStore.isEnabled {
            return
        }

        guard let installationId = DeviceIdentity.shared.installationId else {
            return
        }

        do {
            let requestBody = AppEntryRequest(
                installationId: installationId,
                vendorId: DeviceIdentity.shared.vendorId,
                userId: normalized(userId),
                platform: platform,
                appVersion: appVersion
            )

            guard let url = URL(string: "\(client.baseURL)/app_entry") else {
                return
            }

            var request = client.prepareRequest(
                url: url,
                method: "POST",
                contentType: "application/json"
            )
            request.httpBody = try JSONEncoder().encode(requestBody)

            let (data, response) = try await client.session.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }

            guard (200 ... 299).contains(httpResponse.statusCode) else {
                throw client.rejection(httpResponse, data: data, endpoint: "app_entry")
            }
        } catch {
            print("App entry tracking failed: \(error)")
        }
    }

    private var appVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    private func normalized(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }

        return value
    }
}

private struct AppEntryRequest: Encodable {
    let installationId: String
    let vendorId: String?
    let userId: String?
    let platform: String?
    let appVersion: String?
}
