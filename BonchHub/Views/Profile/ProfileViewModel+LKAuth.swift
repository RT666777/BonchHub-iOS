import UIKit

extension ProfileViewModel {
    func signInWithLK(_ credentials: LKSignIn) {
        guard !isSigningIn, !isSigningOut, !isLoggedIn else { return }
        isSigningIn = true
        signInError = nil
        Task {
            let client = APIClient.shared
            do {
                let session = try await client.signInWithLK(credentials)
                client.clearRefreshToken()
                client.applyAuthSession(session)
                LKAccess.shared.rememberLinkedCredentials(userID: session.user_id,
                    login: credentials.login, password: credentials.password)
                enterProfile(id: session.user_id)
                isSigningIn = false
                await syncUserDataFromServer(uid: session.user_id)
                guard isLoggedIn, lastUserId == session.user_id else { return }
                if let info = try? await userService.fetchSemesterInfo(userId: session.user_id),
                   isLoggedIn, lastUserId == session.user_id {
                    course = info.course
                    semester = info.semester
                }
            } catch let error as LKSignIn.Failure {
                isSigningIn = false
                signInError = error.localizedDescription
            } catch {
                isSigningIn = false
                signInError = "Не удалось связаться с сервером. Проверьте подключение к интернету."
            }
        }
    }

    func enterDemo() {
        guard !isSigningIn, !isSigningOut, !isLoggedIn else { return }
        DemoModeStore.activateReviewAccount()
        course = DemoDataFactory.course
        semester = DemoDataFactory.semester
        enterProfile(id: DemoModeStore.reviewUserId)
    }

    private func enterProfile(id: String) {
        isDemoMode = DemoModeStore.isEnabled
        userId = id
        lastUserId = id
        isSutSessionValid = true
        isLoggedIn = true
        isUniversityAccountLinked = true
    }
}
