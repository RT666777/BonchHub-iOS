import SwiftUI

@main
struct WatchOSWidget_Watch_AppApp: App {
    
    init() {
        WatchSessionManager.shared.activate()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
