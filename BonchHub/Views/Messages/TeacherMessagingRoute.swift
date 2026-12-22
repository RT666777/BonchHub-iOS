import Foundation

enum TeacherMessagingRoute: Equatable {
    case thread(id: String)
    case compose(TeacherMessageRecipient)
    case unavailable
    case unknown

    var isAvailable: Bool { self != .unavailable }
}

extension TeacherChatsStore {
    func messagingRoute(teacherID: Int, fullName: String) -> TeacherMessagingRoute {
        let person = PersonName(fullName)

        if let thread = threads.first(where: { $0.counterparty.teacherID == teacherID }) {
            return .thread(id: thread.id)
        }
        if let person {
            let matching = threads.filter { thread in
                PersonName(thread.counterpartyName).map(person.isSamePerson(as:)) ?? false
            }
            if matching.count == 1, let thread = matching.first {
                return .thread(id: thread.id)
            }
        }

        guard let recipients, !recipients.isEmpty else { return .unknown }
        guard let person else { return .unavailable }

        let matching = recipients.filter { recipient in
            PersonName(recipient.name).map(person.isSamePerson(as:)) ?? false
        }
        guard matching.count == 1, let recipient = matching.first else { return .unavailable }
        return .compose(recipient)
    }
}
