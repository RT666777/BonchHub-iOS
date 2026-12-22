import Foundation

struct ReviewCommentsLinkRequest: Equatable, Identifiable {
    let reviewID: Int
    let teacherID: Int

    var id: String { "\(teacherID)-\(reviewID)" }
}

@MainActor
enum ReviewCommentsDeepLink {
    @discardableResult
    static func present(
        _ request: ReviewCommentsLinkRequest,
        blockedUserIDs: Set<String>,
        using handle: CommentThreadPresentationBridge.Handle
    ) async -> Bool {
        guard let teacher = await teacher(id: request.teacherID) else { return false }

        ChatOverlayPresenter.shared.dismissCurrent(animated: false)

        return handle.present(
            source: ReviewCommentThreadSource(
                reviewID: request.reviewID,
                teacherName: teacher.shortName ?? teacher.fullName,
                teacherAvatarURL: teacher.avatarURL
            ),
            blockedUserIDs: blockedUserIDs
        )
    }

    private static func teacher(id: Int) async -> TeacherProfile? {
        if let details = TeacherDirectoryCache.loadTeacherDetails(for: id)?.value {
            return details
        }
        if let listed = TeacherDirectoryCache.loadTeachers()?.value.first(where: { $0.id == id }) {
            return listed
        }
        return try? await TeacherDirectoryService.shared.fetchTeacherDetails(id: id)
    }
}
