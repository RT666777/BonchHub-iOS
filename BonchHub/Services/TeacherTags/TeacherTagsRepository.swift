import Foundation

nonisolated protocol TeacherTagsRepository: Sendable {
    func snapshot(teacherID: Int, voterID: String?) async throws -> TeacherTagsSnapshot

    func replaceVotes(
        _ update: TeacherTagVotesUpdate,
        teacherID: Int,
        voterID: String
    ) async throws -> TeacherTagsSnapshot

    func report(
        tagID: String,
        reason: TeacherTagReportReason,
        teacherID: Int,
        voterID: String
    ) async throws -> TeacherTagsSnapshot
}
nonisolated enum TeacherTagsRepositoryError: LocalizedError, Equatable {
    case storageUnavailable
    case unavailable
    case tagNotFound
    case invalidTitle(TeacherTagTitle.Problem)
    case duplicateTitle
    case invalidCategory
    case limitReached(TeacherTagLimitReached)
    case titleBlocked(String)
    case refused(String)

    var errorDescription: String? {
        switch self {
        case .storageUnavailable: "Не удалось сохранить теги."
        case .unavailable: "Не удалось связаться с сервером. Проверьте интернет и попробуйте ещё раз."
        case .tagNotFound: "Тег уже удалён или скрыт."
        case .invalidTitle(let problem): problem.message
        case .duplicateTitle: "Тег с такой формулировкой уже есть."
        case .invalidCategory: "Выберите раздел тега."
        case .limitReached(let limit): "\(limit.title). \(limit.message)"
        case .titleBlocked(let title): "Тег «\(title)» у этого преподавателя уже не прошёл проверку."
        case .refused(let message): message
        }
    }
}
