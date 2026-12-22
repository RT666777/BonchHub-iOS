import SwiftUI

extension ProfileViewModel {
    private func isRelinkRequiredError(_ error: Error) -> Bool {
        if let apiError = error as? APIClientError {
            return [401, 403, 404].contains(apiError.statusCode)
        }
        
        return false
    }
    
    private func isTransientSessionError(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            return [
                .timedOut,
                .networkConnectionLost,
                .notConnectedToInternet,
                .cannotConnectToHost,
                .cannotFindHost,
                .dnsLookupFailed
            ].contains(urlError.code)
        }
        
        if let apiError = error as? APIClientError {
            return (500 ... 599).contains(apiError.statusCode)
        }
        
        return false
    }
    
    @discardableResult
    private func attemptSilentSutSessionRecovery(uid: String, attempts: Int = 2) async -> Bool {
        guard !uid.isEmpty else { return false }
        
        for attempt in 1 ... max(attempts, 1) {
            do {
                if let result = try await userService.fetchSemesterInfo(userId: uid) {
                    await MainActor.run {
                        self.isSutSessionValid = true
                        self.course = result.course
                        self.semester = result.semester
                    }
                } else {
                    await MainActor.run {
                        self.isSutSessionValid = true
                    }
                }
                
                return true
            } catch {
                let isLastAttempt = attempt == max(attempts, 1)
                
                if !isLastAttempt && (isTransientSessionError(error) || isRelinkRequiredError(error)) {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    continue
                }
                
                if isRelinkRequiredError(error) {
                    await MainActor.run {
                        self.isSutSessionValid = false
                    }
                } else {
                    print("SUT session check failed without relink requirement: \(error)")
                }
                
                return false
            }
        }
        
        return false
    }
    
    func verifySutSession(uid: String) async {
        guard !uid.isEmpty else { return }
        _ = await attemptSilentSutSessionRecovery(uid: uid)
    }
    
    func prepareForRelink() {
        if DemoModeStore.isEnabled {
            DemoModeStore.deactivate()
            self.isDemoMode = false
        }
        
        self.isUniversityAccountLinked = false
        self.isSutSessionValid = true
        self.isUniversityLoginPresented = true
    }
    
    func syncAutomarkStatus(uid: String) async {
        guard !uid.isEmpty else { return }
        
        do {
            let status = try await userService.fetchAutomarkStatus(userId: uid)
            if self.isAutoAttendanceOn != status {
                await MainActor.run { self.isAutoAttendanceOn = status }
            }
            
            if status {
                await fetchSubjectsAndSelections(uid: uid)
            }
        } catch {
            print(error)
        }
    }
    
    func fetchSubjectsAndSelections(uid: String) async {
        do {
            let savedSelections = try await userService.fetchAutomarkSubjects(userId: uid)
            let catalog: [(name: String, types: [String])]
            if let attendance = try? await userService.fetchAttendanceSubjects(userId: uid) {
                catalog = attendance.map { ($0.name, $0.types ?? []) }
            } else {
                let legacy = (try? await userService.fetchSubjects(userId: uid)) ?? []
                catalog = legacy.map { ($0, []) }
            }

            var names: [String: String] = [:]
            var order: [String] = []
            var types: [String: [String]] = [:]

            func remember(_ subject: String, type: String?) -> String? {
                let name = subject.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = automarkKey(name)
                guard !key.isEmpty else { return nil }
                if names[key] == nil {
                    names[key] = name
                    order.append(key)
                }
                let canonicalName = names[key] ?? name
                if let type {
                    let canonicalType = canonicalAutomarkLessonType(type)
                    if !canonicalType.isEmpty {
                        types[canonicalName, default: []].append(canonicalType)
                    }
                }
                return canonicalName
            }

            for subject in catalog {
                _ = remember(subject.name, type: nil)
                subject.types.forEach { _ = remember(subject.name, type: $0) }
            }

            var wholeSubjectSelections = Set<String>()
            var typedSelections = Set<AutomarkSubjectSelection>()
            for selection in savedSelections {
                guard let name = remember(selection.subject, type: selection.type) else { continue }
                if let type = selection.type {
                    typedSelections.insert(
                        AutomarkSubjectSelection(subject: name, type: canonicalAutomarkLessonType(type))
                    )
                } else {
                    wholeSubjectSelections.insert(name)
                }
            }
            typedSelections = typedSelections.filter { !wholeSubjectSelections.contains($0.subject) }

            let subjects = order
                .compactMap { names[$0] }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            let subjectTypes = types.mapValues { $0.uniqued().sorted() }

            await MainActor.run {
                self.availableSubjects = subjects
                self.availableSubjectTypes = subjectTypes
                self.selectedSubjects = wholeSubjectSelections
                self.selectedSubjectTypes = typedSelections
            }
        } catch {
            print("Failed to fetch subjects or selections: \(error)")
        }
    }

    private func automarkKey(_ value: String) -> String {
        value
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private func canonicalAutomarkLessonType(_ value: String) -> String {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return "" }
        if normalized.contains("лекц") || normalized == "лек" || normalized == "лк" {
            return "Лекция"
        }
        if normalized.contains("практич") || normalized.contains("практ") || normalized == "пз" || normalized == "пр" {
            return "Практика"
        }
        if normalized.contains("лаборатор") || normalized.contains("лаб") || normalized == "лр" {
            return "Лабораторная"
        }
        if normalized.contains("семинар") {
            return "Семинар"
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    func toggleAutomark(isOn: Bool) {
        self.isAutoAttendanceOn = isOn
        
        Task {
            do {
                try await userService.updateAutomarkStatus(userId: lastUserId, isOn: isOn)
                
                if isOn {
                    await fetchSubjectsAndSelections(uid: lastUserId)
                }
            } catch {
                print(error)
                await MainActor.run { self.isAutoAttendanceOn = !isOn }
            }
        }
    }
    
    func updateSelectedSubjects() {
        Task {
            do {
                let wholeSubjectSelections = selectedSubjects
                    .sorted()
                    .map { AutomarkSubjectSelection(subject: $0) }
                let typedSelections = selectedSubjectTypes
                    .filter { !selectedSubjects.contains($0.subject) }
                    .sorted { lhs, rhs in
                        if lhs.subject == rhs.subject {
                            return (lhs.type ?? "") < (rhs.type ?? "")
                        }
                        return lhs.subject < rhs.subject
                    }
                try await userService.updateAutomarkSubjects(userId: lastUserId, subjects: wholeSubjectSelections + typedSelections)
            } catch {
                print("Error updating subjects: \(error)")
            }
        }
    }

    var areAllAutomarkSubjectsSelected: Bool {
        !availableSubjects.isEmpty && selectedSubjectTypes.isEmpty && availableSubjects.allSatisfy { selectedSubjects.contains($0) }
    }

    func toggleAllAutomarkSubjects() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            if areAllAutomarkSubjectsSelected {
                selectedSubjects.removeAll()
                selectedSubjectTypes.removeAll()
            } else {
                selectedSubjects = Set(availableSubjects)
                selectedSubjectTypes.removeAll()
            }
        }
        updateSelectedSubjects()
    }

    func toggleAutomarkSubject(_ subject: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            if selectedSubjects.contains(subject) {
                selectedSubjects.remove(subject)
            } else {
                selectedSubjects.insert(subject)
                selectedSubjectTypes = selectedSubjectTypes.filter { $0.subject != subject }
            }
        }
        updateSelectedSubjects()
    }

    func toggleAutomarkSubjectType(subject: String, type: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            selectedSubjects.remove(subject)
            let selection = AutomarkSubjectSelection(subject: subject, type: type)
            if selectedSubjectTypes.contains(selection) {
                selectedSubjectTypes.remove(selection)
            } else {
                selectedSubjectTypes.insert(selection)
            }
        }
        updateSelectedSubjects()
    }

    func automarkSelectionSummary(for subject: String) -> String? {
        if selectedSubjects.contains(subject) {
            return "Все типы"
        }

        let types = selectedSubjectTypes
            .filter { $0.subject == subject }
            .compactMap(\.type)
            .sorted()

        return types.isEmpty ? nil : types.joined(separator: ", ")
    }

    func isAutomarkSubjectSelected(_ subject: String) -> Bool {
        selectedSubjects.contains(subject) || selectedSubjectTypes.contains { $0.subject == subject }
    }

    func isAutomarkSubjectTypeSelected(subject: String, type: String) -> Bool {
        selectedSubjectTypes.contains(AutomarkSubjectSelection(subject: subject, type: type))
    }

    func linkUniversityAccount(login: String, pass: String) async {
        let currentUserId = userId.isEmpty ? lastUserId : userId
        
        guard !login.isEmpty, !pass.isEmpty, !currentUserId.isEmpty else { return }
        
        await MainActor.run {
            isLinkingLoading = true
            linkErrorMessage = ""
        }
        
        defer {
            Task { @MainActor in isLinkingLoading = false }
        }
        
        if DemoModeStore.isEnabled {
            DemoModeStore.activate(for: currentUserId)
            let demoProfile = DemoModeStore.profile() ?? DemoDataFactory.reviewUserProfile(userId: currentUserId)
            DemoModeStore.saveProfile(demoProfile)
            
            await MainActor.run {
                self.userId = demoProfile.userId
                self.lastUserId = demoProfile.userId
                self.email = demoProfile.email ?? ""
                self.firstName = demoProfile.firstName ?? ""
                self.lastName = demoProfile.lastName ?? ""
                self.description = demoProfile.description ?? ""
                self.status = demoProfile.status ?? ""
                self.avatarUrl = demoProfile.avatar_url
                self.emojiId = demoProfile.emoji_id
                self.statusEmoji = nil
                self.roles = demoProfile.roles ?? []
                self.isDemoMode = true
                self.isLoggedIn = true
                self.isUniversityAccountLinked = true
                self.isSutSessionValid = true
                self.isAutoAttendanceOn = false
                self.availableSubjects = DemoDataFactory.subjects
                self.availableSubjectTypes = DemoDataFactory.subjectTypes
                self.selectedSubjects = Set(DemoDataFactory.selectedSubjects)
                self.selectedSubjectTypes.removeAll()
                self.course = DemoDataFactory.course
                self.semester = DemoDataFactory.semester
                self.applyServerPublicStatus(demoProfile.is_public ?? true)
                self.isShowInLeaderboardsEnabled = demoProfile.show_in_leaderboards ?? true
                self.profileUpdateError = nil
                self.isUniversityLoginPresented = false
            }
            
            return
        }
        
        do {
            let _ = try await userService.linkLKSut(userId: currentUserId, login: login, pass: pass)
            
            await MainActor.run {
                if self.userId.isEmpty {
                    self.userId = currentUserId
                }
                self.isDemoMode = false
                self.isUniversityAccountLinked = true
                self.isSutSessionValid = true
                self.isUniversityLoginPresented = false
            }

            await AcademicInfoStore.shared.reload()

            if let result = try? await userService.fetchSemesterInfo(userId: currentUserId) {
                await MainActor.run {
                    self.course = result.course
                    self.semester = result.semester
                }
            }
            
            await syncAutomarkStatus(uid: currentUserId)
            
        } catch where error.isShownAsRateLimitAlert {
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .timedOut || error.code == .networkConnectionLost {
            await MainActor.run {
                self.linkErrorMessage = "Проблема с сетью. Проверьте подключение к интернету."
                self.showLinkAlert = true
            }
        } catch {
            let failure: LKSignIn.Failure
            if case let APIClientError.httpStatus(status, body) = error {
                failure = LKSignIn.failure(status: status, data: body.map { Data($0.utf8) })
            } else {
                failure = .unavailable
            }
            await MainActor.run {
                self.linkErrorMessage = failure.localizedDescription
                self.showLinkAlert = true
            }
        }
    }
    
    func unlinkUniversityAccount() async {
        let wasDemoMode = DemoModeStore.isEnabled

        if wasDemoMode {
            DemoModeStore.deactivate(restoreAuthSession: true)
        } else {
            do {
                try await userService.unlinkLKSut(userId: userId)
            } catch {
                if case let APIClientError.httpStatus(status, body) = error {
                    unlinkError = LKSignIn.unlinkMessage(status: status, body: body)
                } else {
                    unlinkError = LKSignIn.unlinkMessage(status: 0, body: nil)
                }
                return
            }
        }

        let restoredUserId = APIClient.shared.authenticatedUserId?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let restoredIsLoggedIn = APIClient.shared.hasAuthenticatedSession || UserDefaults.standard.bool(forKey: "isLoggedIn")

        withAnimation {
            self.isDemoMode = false
            self.isLoggedIn = restoredIsLoggedIn
            self.userId = restoredUserId
            self.lastUserId = restoredUserId
            self.isUniversityAccountLinked = false
            self.isAutoAttendanceOn = false
            self.isSutSessionValid = true
            self.course = nil
            self.semester = nil
            self.availableSubjects.removeAll()
            self.availableSubjectTypes.removeAll()
            self.selectedSubjects.removeAll()
            self.selectedSubjectTypes.removeAll()
            self.profileUpdateError = nil
            self.statusEmoji = nil
            self.emojiId = nil
        }

        if !restoredUserId.isEmpty {
            restoreFromKeychain(uid: restoredUserId)
            fetchUserProfile()
        } else {
            self.email = ""
            self.firstName = ""
            self.lastName = ""
            self.description = ""
            self.status = ""
            self.roles = []
            self.avatarUrl = nil
        }
    }
    
    func fetchCourseAndSemester(background: Bool = true) async {
        guard !lastUserId.isEmpty else { return }
        print("🎓 [Course/Sem] fetchCourseAndSemester started. background: \(background)")
        
        if !background {
            await MainActor.run { self.isFetchingCourseInfo = true }
        }
        
        defer {
            print("🎓 [Course/Sem] fetchCourseAndSemester finishing. Restoring isFetchingCourseInfo if needed.")
            if !background {
                Task { @MainActor in self.isFetchingCourseInfo = false }
            }
        }
        
        do {
            print("🎓 [Course/Sem] Fetching semester info for user: \(lastUserId)")
            if let result = try await userService.fetchSemesterInfo(userId: lastUserId) {
                print("🎓 [Course/Sem] Success: got course \(result.course) and semester \(result.semester)")
                await MainActor.run {
                    self.course = result.course
                    self.semester = result.semester
                }
            } else {
                print("🎓 [Course/Sem] Result was nil from fetchSemesterInfo.")
            }
        } catch {
            print("🎓 [Course/Sem] Failed to fetch course and semester with error: \(error)")
        }
    }

    func recoverSutSessionBeforeShowingRelinkPrompt() {
        guard isUniversityAccountLinked, !lastUserId.isEmpty else {
            showInvalidSessionAlert = true
            return
        }
        
        Task {
            let recovered = await attemptSilentSutSessionRecovery(uid: lastUserId)
            if !recovered && !isSutSessionValid {
                await MainActor.run {
                    self.showInvalidSessionAlert = true
                }
            }
        }
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
