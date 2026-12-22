import SwiftUI

struct SearchResultOpener {
    let openDeepLink: OpenDeepLinkAction
    let pushMenuRoutes: ([MenuRoute]) -> Void
    let showUniversityAccountRequired: () -> Void
    let showScheduleGroupPicker: ShowScheduleGroupPickerAction
    let presentUsernameQRCode: () -> Bool
    let presentEditProfile: () -> Void
    let closeSearch: () -> Void

    func callAsFunction(_ item: SearchItem) {
        if item.isLocked {
            showUniversityAccountRequired()
            return
        }

        if let action = item.action, perform(action) {
            return
        }

        switch item.kind {
        case .teacher:
            if let teacherID = item.teacherId {
                pushMenuRoutes([.teacher(id: teacherID)])
                return
            }
        case .letter:
            if let letterID = item.letterId {
                TeacherLetterRequest.shared.request(letterID: letterID, box: item.box ?? MessageBox.inbox.rawValue)
            }
        case .person, .chat:
            if item.link == nil, let userID = item.userId {
                pushMenuRoutes([.publicProfile(PublicProfileRoute(userId: userID))])
                return
            }
        default:
            break
        }

        guard let link = item.link, let deepLink = DeepLink(urlString: link) else { return }
        if deepLink.destination == .tabRoot(.menu) {
            closeSearch()
            return
        }
        openDeepLink(deepLink)
    }

    private func perform(_ action: String) -> Bool {
        switch action {
        case "task.create":
            TasksStore.shared.requestNewTask()
            openDeepLink(DeepLink(destination: .menu(.tasks)))
            return true
        case "schedule.change_group":
            showScheduleGroupPicker()
            return true
        case "profile.qr":
            return presentUsernameQRCode()
        case "profile.edit":
            presentEditProfile()
            return true
        default:
            return false
        }
    }
}

struct ShowScheduleGroupPickerAction {
    private let action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    func callAsFunction() {
        action()
    }
}

private struct ShowScheduleGroupPickerKey: EnvironmentKey {
    static let defaultValue = ShowScheduleGroupPickerAction {}
}

extension EnvironmentValues {
    var showScheduleGroupPicker: ShowScheduleGroupPickerAction {
        get { self[ShowScheduleGroupPickerKey.self] }
        set { self[ShowScheduleGroupPickerKey.self] = newValue }
    }
}
