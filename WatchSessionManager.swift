import Foundation
import WatchConnectivity
import WidgetKit
import Combine

struct WatchWeekSchedulePayload: Codable, Sendable {
    let groupId: String
    let weekOfYear: Int
    let yearForWeek: Int
    let scheduleData: Data
}

struct WatchSyncSnapshot: Codable, Sendable {
    let selectedGroupName: String
    let selectedGroupId: String
    let schedules: [WatchWeekSchedulePayload]
    let generatedAt: Date
}

final class WatchSessionManager: NSObject, ObservableObject, WCSessionDelegate {
    
    static let shared = WatchSessionManager()
    
    static let watchAppGroup = "group.org.bonchhub.community"
    
    private let scheduleDirectory = "WatchSchedule"
    
    private override init() {
        super.init()
    }

    static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: watchAppGroup)
    }
    
    static var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: watchAppGroup)
    }

    private enum Keys {
        static let syncPayload = "syncPayload"
        static let syncGeneratedAt = "syncGeneratedAt"
        static let latestAppliedSyncAt = "watch_latestAppliedSyncAt"
        static let selectedGroupId = "watch_selectedGroupId"
        static let selectedGroupName = "watch_selectedGroupName"
    }

    func activate() {
        guard WCSession.isSupported() else {
            print("[WatchSession] WCSession not supported on this device")
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    #if os(iOS)
    func sendScheduleToWatch(lessons: [Lesson], groupId: String, weekOfYear: Int, yearForWeek: Int) {
        guard let defaults = WatchSessionManager.sharedDefaults,
              let groupName = defaults.string(forKey: "selectedGroupName") else {
            print("[WatchSession] Missing selected group in shared defaults")
            return
        }

        let group = GroupResponse(group_name: groupName, group_id: groupId)
        let schedule = WatchWeekSchedulePayload(
            groupId: groupId,
            weekOfYear: weekOfYear,
            yearForWeek: yearForWeek,
            scheduleData: (try? JSONEncoder().encode(lessons)) ?? Data()
        )
        sendScheduleSnapshotToWatch(group: group, schedules: [schedule])
    }

    func sendSelectedGroupToWatch(groupName: String, groupId: String) {
        let group = GroupResponse(group_name: groupName, group_id: groupId)
        sendScheduleSnapshotToWatch(group: group, schedules: [])
    }

    func sendScheduleSnapshotToWatch(group: GroupResponse, schedules: [WatchWeekSchedulePayload]) {
        guard WCSession.default.activationState == .activated,
              WCSession.default.isPaired,
              WCSession.default.isWatchAppInstalled else {
            print("[WatchSession] Watch not available")
            return
        }
        
        do {
            let snapshot = WatchSyncSnapshot(
                selectedGroupName: group.group_name,
                selectedGroupId: group.group_id,
                schedules: schedules,
                generatedAt: Date()
            )
            let payload = try JSONEncoder().encode(snapshot)
            let message: [String: Any] = [
                Keys.syncPayload: payload,
                Keys.syncGeneratedAt: snapshot.generatedAt.timeIntervalSince1970
            ]

            do {
                try WCSession.default.updateApplicationContext(message)
            } catch {
                print("[WatchSession] Failed to update application context: \(error)")
            }

            WCSession.default.transferUserInfo(message)

            let weekSummary = schedules
                .map { "\($0.yearForWeek)-W\($0.weekOfYear):\($0.scheduleData.count)b" }
                .joined(separator: ", ")
            print("[WatchSession] Sent snapshot: group=\(group.group_id), weeks=[\(weekSummary)]")
        } catch {
            print("[WatchSession] Failed to send snapshot: \(error)")
        }
    }
    #endif

    #if os(watchOS)
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        print("[WatchSession] Received applicationContext")
        processIncomingPayload(applicationContext)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String : Any] = [:]) {
        print("[WatchSession] Received userInfo")
        processIncomingPayload(userInfo)
    }
    
    private func processIncomingPayload(_ payload: [String: Any]) {
        guard let data = payload[Keys.syncPayload] as? Data else {
            print("[WatchSession] Ignored payload without sync data")
            return
        }

        do {
            let snapshot = try JSONDecoder().decode(WatchSyncSnapshot.self, from: data)

            guard shouldApply(snapshot: snapshot) else {
                print("[WatchSession] Ignored stale snapshot from \(snapshot.generatedAt)")
                return
            }

            applySnapshot(snapshot)
        } catch {
            print("[WatchSession] Failed to decode snapshot: \(error)")
        }
    }
    
    private func shouldApply(snapshot: WatchSyncSnapshot) -> Bool {
        guard let defaults = WatchSessionManager.sharedDefaults else { return true }
        guard let lastApplied = defaults.object(forKey: Keys.latestAppliedSyncAt) as? Date else { return true }
        return snapshot.generatedAt >= lastApplied
    }

    private func applySnapshot(_ snapshot: WatchSyncSnapshot) {
        saveGroupLocally(groupName: snapshot.selectedGroupName, groupId: snapshot.selectedGroupId)

        for schedule in snapshot.schedules {
            saveScheduleLocally(
                data: schedule.scheduleData,
                groupId: schedule.groupId,
                weekOfYear: schedule.weekOfYear,
                yearForWeek: schedule.yearForWeek
            )
        }

        if let defaults = WatchSessionManager.sharedDefaults {
            defaults.set(snapshot.generatedAt, forKey: Keys.latestAppliedSyncAt)
            defaults.synchronize()
        }

        DispatchQueue.main.async {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func saveGroupLocally(groupName: String, groupId: String) {
        guard let defaults = WatchSessionManager.sharedDefaults else {
            print("[WatchSession] ERROR: Cannot access App Group UserDefaults!")
            return
        }
        defaults.set(groupId, forKey: Keys.selectedGroupId)
        defaults.set(groupName, forKey: Keys.selectedGroupName)
        defaults.synchronize()
        print("[WatchSession] Saved group: \(groupName) (\(groupId))")
    }
    
    private func saveScheduleLocally(data: Data, groupId: String, weekOfYear: Int, yearForWeek: Int) {
        let fileName = "schedule_\(groupId)_\(yearForWeek)_\(weekOfYear).json"
        
        if let dir = getWatchScheduleDirectory() {
            let fileURL = dir.appendingPathComponent(fileName)
            do {
                try data.write(to: fileURL, options: .atomic)
                print("[WatchSession] Saved schedule: \(fileName) (\(data.count) bytes)")
            } catch {
                print("[WatchSession] Failed to save schedule: \(error)")
            }
        } else {
            print("[WatchSession] ERROR: Cannot get schedule directory!")
        }
    }
    
    func getWatchScheduleDirectory() -> URL? {
        guard let container = WatchSessionManager.sharedContainerURL else {
            print("[WatchSession] ERROR: Cannot access App Group container!")
            return nil
        }
        let dir = container.appendingPathComponent(scheduleDirectory)
        
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
    #endif

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let error = error {
            print("[WatchSession] Activation failed: \(error)")
        } else {
            print("[WatchSession] Activated with state: \(activationState.rawValue)")
        }
        
        #if os(iOS)
        if activationState == .activated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                let manager = SharedScheduleManager()
                manager.syncCurrentScheduleToWatch()
                print("[WatchSession] Initial sync triggered")
            }
        }
        #endif
        
        #if os(watchOS)
        let context = session.receivedApplicationContext
        if !context.isEmpty {
            print("[WatchSession] Processing existing context on activation")
            processIncomingPayload(context)
        }
        #endif
    }
    
    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) { }
    func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }
    #endif
}
