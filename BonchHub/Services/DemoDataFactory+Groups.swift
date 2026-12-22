import UIKit

extension DemoDataFactory {
    struct DemoGroupChats {
        let chats: [UserChat]
        let messagesByChat: [String: [UserMessage]]
    }

    nonisolated static let demoGroupChatIds: Set<Int> = [503, 504]

    static func demoGroupChats(currentUserId: String) -> DemoGroupChats {
        func person(_ id: String, _ first: String, _ last: String) -> UserChatPeer {
            UserChatPeer(userId: id, firstName: first, lastName: last, avatarURL: nil, status: nil, emojiId: nil, isPublic: true)
        }
        let me = person(currentUserId, "Саша", "Невский")
        let maria = person("demo-user-2", "Мария", "Лебедева")
        let igor = person("demo-user-3", "Игорь", "Павлов")
        let sofia = person("demo-user-4", "Софья", "Орлова")
        let daniil = person("demo-user-5", "Даниил", "Морозов")

        let photo = UserMessagePhoto(
            source: .remote(
                id: 990_001,
                full: URL(string: "https://demo.invalid/messaging/photos/990001/full")!,
                preview: URL(string: "https://demo.invalid/messaging/photos/990001/preview")!,
                thumbnail: URL(string: "https://demo.invalid/messaging/photos/990001/thumbnail")!
            ),
            pixelWidth: 640,
            pixelHeight: 640,
            placeholder: groupPhotoPlaceholder()
        )

        let chatId = 503
        let start = Date().addingTimeInterval(-3_060 - 35 * 60)
        var nextId = 301
        func at(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        func message(
            _ sender: UserChatPeer,
            _ body: String?,
            at time: TimeInterval,
            service: UserMessageService? = nil,
            reactions: UserMessageReactions = .empty
        ) -> UserMessage {
            defer { nextId += 1 }
            let date = at(time)
            return UserMessage(
                localId: "demo-msg-\(nextId)",
                messageId: nextId,
                chatId: chatId,
                senderUserId: sender.userId,
                clientMessageId: nil,
                body: body,
                messageType: service == nil ? "text" : "service",
                sentAt: date,
                deliveredAt: date.addingTimeInterval(5),
                readAt: date.addingTimeInterval(30),
                editedAt: nil,
                deletedAt: nil,
                version: 1,
                isDeleted: false,
                localFailure: nil,
                reactions: reactions,
                service: service
            )
        }

        let projectMessages = [
            message(me, nil, at: 0, service: UserMessageService(
                action: .groupCreated,
                targetUserIds: [maria.userId, igor.userId, sofia.userId],
                title: "Курсовой проект"
            )),
            message(me, nil, at: 20, service: UserMessageService(action: .membersAdded, targetUserIds: [daniil.userId])),
            message(maria, "Всем привет! Давайте распределим разделы.", at: 600),
            message(maria, "Я возьму введение и обзор литературы.", at: 640),
            message(igor, "Беру архитектуру и диаграммы.", at: 900, reactions: UserMessageReactions(
                items: [UserMessageReaction(emoji: "👍", count: 2, userIds: [maria.userId, currentUserId])],
                version: 1
            )),
            message(sofia, "Тогда на мне тестирование 🙌", at: 1_200),
            message(me, "Отлично, соберу всё в один документ к пятнице.", at: 1_500, reactions: UserMessageReactions(
                items: [
                    UserMessageReaction(emoji: "🔥", count: 3, userIds: [maria.userId, igor.userId, sofia.userId]),
                    UserMessageReaction(emoji: "👍", count: 1, userIds: [daniil.userId])
                ],
                version: 1
            )),
            message(igor, nil, at: 2_400, service: UserMessageService(action: .avatarChanged, photo: photo)),
            message(daniil, "Можно я ещё сделаю презентацию к защите?", at: 3_000),
            message(daniil, "Шаблон уже нашёл, вечером покажу.", at: 3_060)
        ]

        let projectGroup = UserChat(
            id: chatId,
            chatType: "group",
            peer: .group(chatId: chatId, title: "Курсовой проект"),
            lastMessage: projectMessages.last,
            unreadCount: 2,
            lastEventId: 9003,
            createdAt: at(0),
            updatedAt: at(3_060),
            members: [me, maria, igor, sofia, daniil],
            group: UserChatGroupInfo(
                title: "Курсовой проект",
                avatar: photo,
                memberCount: 5,
                viewerRole: .owner,
                createdByUserId: currentUserId,
                roles: [currentUserId: .owner, igor.userId: .admin]
            )
        )

        let headmanChatId = 504
        let headmanSentAt = Date().addingTimeInterval(-7 * 3_600)
        let headmanMessages = [
            UserMessage(
                localId: "demo-msg-401", messageId: 401, chatId: headmanChatId, senderUserId: sofia.userId,
                clientMessageId: nil, body: "Завтра пары в 337 не будет, идём в 520. Вход со двора.", messageType: "text",
                sentAt: headmanSentAt, deliveredAt: nil, readAt: nil,
                editedAt: nil, deletedAt: nil, version: 1, isDeleted: false, localFailure: nil
            )
        ]
        let headmanGroup = UserChat(
            id: headmanChatId,
            chatType: "group",
            peer: .group(chatId: headmanChatId, title: "ДЕМО-01"),
            lastMessage: headmanMessages.last,
            unreadCount: 3,
            lastEventId: 9004,
            createdAt: headmanSentAt.addingTimeInterval(-90 * 86_400),
            updatedAt: headmanSentAt,
            members: [me, sofia, maria, igor],
            group: UserChatGroupInfo(
                title: "ДЕМО-01",
                memberCount: 27,
                viewerRole: .member,
                roles: [sofia.userId: .owner]
            ),
            isMuted: true
        )

        return DemoGroupChats(
            chats: [projectGroup, headmanGroup],
            messagesByChat: ["\(chatId)": projectMessages, "\(headmanChatId)": headmanMessages]
        )
    }

    private static func groupPhotoPlaceholder() -> Data? {
        let size = CGSize(width: 24, height: 24)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor(rgb: 0x3DC0D3).cgColor, UIColor(rgb: 0x6B56D9).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 24, y: 24), options: [])
            }
            UIColor.white.withAlphaComponent(0.85).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 6, y: 5, width: 7, height: 7))
            context.cgContext.fillEllipse(in: CGRect(x: 13, y: 9, width: 6, height: 6))
            context.cgContext.fillEllipse(in: CGRect(x: 3, y: 13, width: 13, height: 12))
            context.cgContext.fillEllipse(in: CGRect(x: 12, y: 16, width: 11, height: 10))
        }
        return image.pngData()
    }
}
