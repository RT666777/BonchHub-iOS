import UIKit
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        Task { await TaskReminderScheduler.registerCategory() }
        
        WatchSessionManager.shared.activate()

        VideoPlaybackResolver.install()

        AwardStickerLibrary.scheduleCacheEviction()
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: nil
        ) { _ in
            AwardStickerLibrary.scheduleCacheEviction()
        }
        AwardsStore.shared.startObservingApp()

        WinterWeather.shared.start()

        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let tokenParts = deviceToken.map { data in String(format: "%02.2hhx", data) }
        let token = tokenParts.joined()
        
        UserDefaults.standard.set(token, forKey: "deviceToken")
    }
    
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print(error)
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard userInfo["type"] as? String == "tasks_changed" else {
            completionHandler(.noData)
            return
        }
        MainActor.assumeIsolated {
            _ = Task {
                let changed = await TasksStore.shared.handleRemoteChange()
                completionHandler(changed ? .newData : .noData)
            }
        }
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        MainActor.assumeIsolated {
            NotificationFeedStore.shared.invalidate()
            Task { await NotificationFeedStore.shared.reload() }
        }

        completionHandler([.banner, .sound, .badge])
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        if response.notification.request.content.categoryIdentifier == TaskReminderScheduler.categoryIdentifier,
           response.actionIdentifier != UNNotificationDefaultActionIdentifier,
           response.actionIdentifier != UNNotificationDismissActionIdentifier {
            let actionIdentifier = response.actionIdentifier
            let content = response.notification.request.content
            MainActor.assumeIsolated {
                _ = Task {
                    await TasksStore.shared.handleNotificationAction(actionIdentifier, content: content)
                    completionHandler()
                }
            }
            return
        }
        MainActor.assumeIsolated {
            PushRouteInbox.shared.receive(userInfo)
            NotificationFeedStore.shared.invalidate()
        }

        completionHandler()
    }
}
