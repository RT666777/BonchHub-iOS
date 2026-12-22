import Foundation
import Combine

@MainActor
class ServerStatusViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var statusResponse: ServerStatusResponse?
    @Published var isServerDown = false
    
    func fetchStatus() async {
        guard !isLoading else { return }
        
        isLoading = true
        isServerDown = false

        if DemoModeStore.isEnabled {
            self.statusResponse = ServerStatusResponse(
                apiServer: APIServerStatus(status: "online", message: nil),
                sutRu: WebsiteStatus(status: "online", statusCode: 200),
                lkSutRu: WebsiteStatus(status: "online", statusCode: 200)
            )
            self.isServerDown = false
            isLoading = false
            return
        }

        do {
            let emptyBody: EmptyBody? = nil

            let response: ServerStatusResponse = try await APIClient.shared.performRequest(
                endpoint: "status",
                method: "GET",
                body: emptyBody,
                timeoutInterval: 5.0
            )

            self.statusResponse = response
            self.isServerDown = false

        } catch {
            print("Ошибка загрузки статуса серверов: \(error.localizedDescription)")
            self.statusResponse = nil
            self.isServerDown = true
        }

        isLoading = false
    }
}
