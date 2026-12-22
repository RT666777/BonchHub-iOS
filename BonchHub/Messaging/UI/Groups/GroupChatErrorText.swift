import Foundation

nonisolated enum GroupChatOperation {
    case create
    case addMembers
    case rename
    case setAvatar
    case removeMember
    case setRole
    case leave
    case mute
    case refresh
}

struct GroupChatErrorText: Equatable {
    let title: String
    let message: String

    static func isSilent(_ error: Error) -> Bool {
        error.isCancellation || error.isShownAsRateLimitAlert
    }

    static func make(
        for error: Error,
        operation: GroupChatOperation,
        name: (String) -> String? = { _ in nil }
    ) -> GroupChatErrorText {
        if let unavailable = error as? UserMessagingMembersUnavailable {
            return membersUnavailable(unavailable, operation: operation, name: name)
        }

        if isOffline(error) {
            return GroupChatErrorText(
                title: "Нет подключения",
                message: "Проверьте интернет и попробуйте ещё раз."
            )
        }

        if let notice = error.rateLimitNotice {
            return GroupChatErrorText(title: "Слишком часто", message: notice.summary())
        }

        if let apiError = error as? APIClientError {
            switch apiError {
            case .unsupported(let message):
                return GroupChatErrorText(title: failureTitle(operation), message: message)
            case .missingSession, .sessionExpired:
                return GroupChatErrorText(
                    title: failureTitle(operation),
                    message: apiError.errorDescription ?? "Войдите в аккаунт заново."
                )
            case .httpStatus(let status, _):
                return http(status: status, operation: operation)
            case .rateLimited:
                break
            }
        }

        return GroupChatErrorText(
            title: failureTitle(operation),
            message: "Что-то пошло не так. Попробуйте ещё раз чуть позже."
        )
    }

    private static func membersUnavailable(
        _ unavailable: UserMessagingMembersUnavailable,
        operation: GroupChatOperation,
        name: (String) -> String?
    ) -> GroupChatErrorText {
        let names = unavailable.userIds.compactMap(name)
        let isSingle = unavailable.userIds.count == 1
        let consequence = operation == .create
            ? "Группа не создана — уберите их из списка и попробуйте снова."
            : "Никто не добавлен — уберите их из списка и попробуйте снова."
        let who: String
        if names.count == unavailable.userIds.count, !names.isEmpty {
            who = isSingle
                ? "\(names[0]) нельзя добавить в группу."
                : "Нельзя добавить в группу: \(list(names))."
        } else {
            who = isSingle
                ? "Этого человека нельзя добавить в группу."
                : "Некоторых из выбранных людей нельзя добавить в группу."
        }
        return GroupChatErrorText(
            title: isSingle ? "Не получится добавить" : "Не всех можно добавить",
            message: "\(who) Так бывает, если в настройках приватности разрешено добавлять в группы не всем, аккаунт удалён или между вами блокировка. \(consequence)"
        )
    }

    private static func http(status: Int, operation: GroupChatOperation) -> GroupChatErrorText {
        let title = failureTitle(operation)
        switch status {
        case 403:
            return GroupChatErrorText(title: "Нет прав", message: forbiddenMessage(operation))
        case 404:
            switch operation {
            case .removeMember, .setRole:
                return GroupChatErrorText(title: title, message: "Этого человека уже нет в группе.")
            default:
                return GroupChatErrorText(title: title, message: "Вы больше не состоите в этой группе.")
            }
        case 409:
            switch operation {
            case .setAvatar, .create:
                if operation == .create {
                    return GroupChatErrorText(
                        title: title,
                        message: "Не удалось приложить фото. Выберите его ещё раз или создайте группу без фото."
                    )
                }
                return GroupChatErrorText(title: title, message: "Не удалось поставить фото. Выберите его ещё раз.")
            default:
                return GroupChatErrorText(
                    title: "Группа заполнена",
                    message: "В группе может быть не больше 200 участников."
                )
            }
        case 400:
            switch operation {
            case .create, .rename:
                return GroupChatErrorText(title: title, message: "Название должно быть от 1 до 128 символов.")
            case .setRole:
                return GroupChatErrorText(title: title, message: "Свою роль поменять нельзя.")
            default:
                return GroupChatErrorText(title: title, message: "Сервер не принял запрос.")
            }
        case 500...599:
            return GroupChatErrorText(title: title, message: "Сервер сейчас недоступен. Попробуйте чуть позже.")
        default:
            return GroupChatErrorText(title: title, message: "Что-то пошло не так. Попробуйте ещё раз чуть позже.")
        }
    }

    private static func forbiddenMessage(_ operation: GroupChatOperation) -> String {
        switch operation {
        case .rename, .setAvatar:
            return "Менять название и фото могут только владелец и админы."
        case .removeMember:
            return "Исключать участников могут только владелец и админы, а админов — только владелец."
        case .setRole:
            return "Назначать админов и передавать владение может только владелец."
        default:
            return "У вас нет прав на это действие."
        }
    }

    private static func failureTitle(_ operation: GroupChatOperation) -> String {
        switch operation {
        case .create: return "Не удалось создать группу"
        case .addMembers: return "Не удалось добавить"
        case .rename: return "Не удалось переименовать"
        case .setAvatar: return "Не удалось сменить фото"
        case .removeMember: return "Не удалось исключить"
        case .setRole: return "Не удалось сменить роль"
        case .leave: return "Не удалось выйти"
        case .mute: return "Не удалось изменить уведомления"
        case .refresh: return "Не удалось обновить"
        }
    }

    static func isOffline(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else { return false }
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
             NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost, NSURLErrorDataNotAllowed,
             NSURLErrorInternationalRoamingOff, NSURLErrorDNSLookupFailed:
            return true
        default:
            return false
        }
    }

    private static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " и " + names[names.count - 1]
    }
}
