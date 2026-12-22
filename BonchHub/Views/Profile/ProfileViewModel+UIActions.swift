import SwiftUI
import UserNotifications

extension ProfileViewModel {
    func handleUniversityAction() {
        if isUniversityAccountLinked && isSutSessionValid {
            showUniversityUnlinkConfirmation = true
        } else if isUniversityAccountLinked && !isSutSessionValid {
            recoverSutSessionBeforeShowingRelinkPrompt()
        } else {
            isUniversityLoginPresented = true
        }
    }
    
    func handleAutoAttendanceToggle(_ value: Bool) {
        if value && !isUniversityAccountLinked {
            showLinkError = true
            DispatchQueue.main.async { self.isAutoAttendanceOn = false }
        } else {
            toggleAutomark(isOn: value)
        }
    }
    
    func handleNotificationToggle(_ value: Bool) {
        guard value else {
            withAnimation { isNotificationsOn = false }
            return
        }
        Task {
            let granted = await requestSystemNotificationsIfNeeded()
            if granted {
                withAnimation { isNotificationsOn = true }
            } else {
                showSystemSettingsAlert = true
            }
        }
    }

    func requestSystemNotificationsIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        applySystemNotificationStatus(status)
        if isSystemNotificationsEnabled {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return isSystemNotificationsEnabled
    }
}
