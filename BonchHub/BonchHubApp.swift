import SwiftUI
import SwiftData

@main
struct BonchHubApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    
    @StateObject private var appCoordinator = AppCoordinator()
    @StateObject private var lifecycleCoordinator = AppLifecycleCoordinator()
    
    init() {
        if APIClient.shared.baseURL == "https://demo.invalid", !DemoModeStore.isEnabled {
            DemoModeStore.activateReviewAccount()
        }
        AccountPreferencesStore.shared.start()
        let appearance = UITabBarAppearance()
        
        if #available(iOS 18.0, *) {
            appearance.configureWithOpaqueBackground()
        } else {
            appearance.configureWithTransparentBackground()
        }
        
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance

        BackButtonMenuRemoval.install()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView(appCoordinator: appCoordinator)
        }
        .onChange(of: scenePhase) { _, newPhase in
            lifecycleCoordinator.handleScenePhase(newPhase, appCoordinator: appCoordinator)
        }
    }
}
