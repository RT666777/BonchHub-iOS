import Foundation

final class AcademicInfoService {
    private let client = APIClient.shared

    func fetch() async throws -> AcademicInfo {
        if DemoModeStore.isEnabled {
            return DemoAcademicInfo.current
        }

        let response: AcademicInfoDTO = try await client.performRequest(
            endpoint: "me/academic_info",
            method: "GET",
            body: nil as EmptyBody?,
            requiresAuthenticatedSession: true
        )
        return response.info
    }

    func setVisibleFields(_ fields: Set<AcademicField>) async throws -> AcademicInfo {
        if DemoModeStore.isEnabled {
            DemoAcademicInfo.visibleFields = fields
            return DemoAcademicInfo.current
        }

        let response: AcademicInfoDTO = try await client.performRequest(
            endpoint: "me/academic_info/visibility",
            method: "PUT",
            body: UpdateAcademicVisibilityRequest(fields),
            requiresAuthenticatedSession: true
        )
        return response.info
    }
}

private enum DemoAcademicInfo {
    static var visibleFields: Set<AcademicField> = [.group, .course]

    static var current: AcademicInfo {
        AcademicInfo(
            values: AcademicValues([
                .group: DemoDataFactory.defaultGroup.group_name,
                .course: String(DemoDataFactory.course),
                .faculty: DemoDataFactory.availableGroups[0].faculty_name
            ]),
            visibleFields: visibleFields,
            syncedAt: Date()
        )
    }
}
