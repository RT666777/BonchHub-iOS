import SwiftUI

struct TeachersListView: View {
    @StateObject private var store = TeacherDirectoryStore()
    @StateObject private var groupStore = GroupTeachersStore()
    @StateObject private var dayStatus = TeacherDayStatusStore()
    @State private var searchText = ""
    @State private var sortOption: TeachersSortOption = .nameAscending
    @AppStorage("teachersDirectoryScope") private var scope: TeachersScope = .all
    @State private var departmentID: TeacherDepartment.ID?
    @State private var isDepartmentPickerPresented = false
    @State private var slice = TeachersListSlice()

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredTeachers: [TeacherProfile] {
        slice.teachers(
            from: TeachersListSlice.Source(
                teachers: store.teachers,
                revision: store.revision,
                scope: scope,
                groupLinks: groupStore.links,
                groupRevision: groupStore.revision
            ),
            departmentID: departmentID,
            sortOption: sortOption,
            query: trimmedQuery
        )
    }

    private var departmentCatalog: TeacherDepartmentCatalog {
        slice.departments(
            from: TeachersListSlice.Source(
                teachers: store.teachers,
                revision: store.revision,
                scope: scope,
                groupLinks: groupStore.links,
                groupRevision: groupStore.revision
            )
        )
    }

    private var selectedDepartment: TeacherDepartment? {
        TeacherDepartment(departmentID)
    }

    private var groupRatingSummary: (average: Double, reviewsCount: Int)? {
        guard scope == .group else { return nil }

        let groupTeachers = store.teachers.filter { groupStore.links[$0.id] != nil }
        let ratedTeachers = groupTeachers.filter { !$0.isUnrated }
        guard !ratedTeachers.isEmpty else { return nil }

        let average = ratedTeachers.reduce(0.0) { $0 + $1.averageRating } / Double(ratedTeachers.count)
        let reviewsCount = groupTeachers.reduce(0) { $0 + $1.reviewCount }
        return (average, reviewsCount)
    }

    var body: some View {
        List {
            filterSection

            if let summary = groupRatingSummary {
                Section {
                    GroupTeachersRatingSummaryCard(
                        average: summary.average,
                        reviewsCount: summary.reviewsCount
                    )
                }
            }

            if let statusMessage, !filteredTeachers.isEmpty {
                Section {
                    Label(statusMessage, systemImage: "wifi.exclamationmark")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if isLoadingFirstPage {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else if filteredTeachers.isEmpty, !trimmedQuery.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else if filteredTeachers.isEmpty, let selectedDepartment {
                    departmentUnavailableView(selectedDepartment)
                } else {
                    ForEach(filteredTeachers) { teacher in
                        NavigationLink {
                            TeacherDetailView(teacherID: teacher.id)
                                .environmentObject(store)
                        } label: {
                            TeacherRowView(
                                teacher: teacher,
                                subtitle: subtitle(for: teacher),
                                status: dayStatus.status(for: teacher.id),
                                nameLineLimit: scope == .group ? 2 : nil
                            )
                        }
                        .listRowBackground(Color(UIColor.secondarySystemGroupedBackground))
                    }
                }
            } header: {
                if scope == .group, let groupName = groupStore.group?.name {
                    Text("Ведут у группы \(groupName)")
                }
            }
        }
        .winterListBackground()
        .overlay {
            unavailableOverlay
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 0, for: .scrollContent)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .navigationTitle("Преподаватели")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Picker("Сортировка", selection: $sortOption) {
                        ForEach(TeachersSortOption.allCases) { option in
                            Label(option.title, systemImage: option.systemImage)
                                .tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle")
                }
                .accessibilityLabel("Параметры сортировки")
            }
        }
        .searchable(text: $searchText, prompt: "Поиск преподавателя")
        .sheet(isPresented: $isDepartmentPickerPresented) {
            TeacherDepartmentPicker(
                catalog: departmentCatalog,
                selection: departmentID,
                onSelect: { departmentID = $0 }
            )
        }
        .task {
            await store.loadTeachers()
        }
        .task(id: store.revision) {
            await dayStatus.load(demoTeacherIDs: store.teachers.map(\.id))
        }
        .task(id: scope) {
            guard scope == .group else { return }
            await groupStore.load()
        }
        .onAppear {
            guard groupStore.hasSelectedGroup else {
                scope = .all
                return
            }

            guard scope == .group else { return }
            Task {
                await groupStore.load()
            }
        }
        .refreshable {
            async let dayStatusRefresh: Void = dayStatus.load(forceRefresh: true)
            await store.loadTeachers(forceRefresh: true)
            if scope == .group {
                await groupStore.load(forceRefresh: true)
            }
            await dayStatusRefresh
        }
    }

    @ViewBuilder
    private var filterSection: some View {
        let showsScope = groupStore.hasSelectedGroup
        let showsDepartment = departmentID != nil || !departmentCatalog.isEmpty

        if showsScope || showsDepartment {
            Section {
            } header: {
                VStack(alignment: .leading, spacing: 10) {
                    if showsScope {
                        Picker("Кого показывать", selection: $scope) {
                            ForEach(TeachersScope.allCases) { scope in
                                Text(scope.title).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    if showsDepartment {
                        TeacherDepartmentChip(
                            selection: selectedDepartment,
                            onChoose: { isDepartmentPickerPresented = true },
                            onClear: { departmentID = nil }
                        )
                    }
                }
                .font(.body)
                .foregroundStyle(Color(UIColor.label))
                .textCase(nil)
                .listRowInsets(EdgeInsets())
                .padding(.bottom, 2)
            }
            .listSectionSpacing(8)
        }
    }

    private func departmentUnavailableView(_ department: TeacherDepartment) -> some View {
        ContentUnavailableView {
            Label(
                scope == .group ? "У группы не ведут" : "Никого с этой кафедры",
                systemImage: "building.columns"
            )
        } description: {
            Text(department.title)
        } actions: {
            Button("Показать все кафедры") {
                departmentID = nil
            }
        }
    }

    private var statusMessage: String? {
        if scope == .group, let errorMessage = groupStore.errorMessage {
            return errorMessage
        }
        return store.errorMessage
    }

    private var isLoadingFirstPage: Bool {
        if store.teachers.isEmpty {
            return store.isLoading
        }
        guard scope == .group, groupStore.links.isEmpty else { return false }
        return groupStore.isLoading || !groupStore.hasLoadedOnce
    }

    @ViewBuilder
    private var unavailableOverlay: some View {
        if store.teachers.isEmpty, !store.isLoading, let errorMessage = store.errorMessage {
            ContentUnavailableView(
                "Не удалось загрузить преподавателей",
                systemImage: "person.2.slash",
                description: Text(errorMessage)
            )
        } else if scope == .group, groupStore.links.isEmpty, groupStore.hasLoadedOnce, !groupStore.isLoading, trimmedQuery.isEmpty {
            if let errorMessage = groupStore.errorMessage {
                ContentUnavailableView(
                    "Не удалось загрузить преподавателей группы",
                    systemImage: "person.2.slash",
                    description: Text(errorMessage)
                )
            } else {
                ContentUnavailableView(
                    "Занятий не нашлось",
                    systemImage: "calendar.badge.exclamationmark",
                    description: Text("В расписании группы нет пар с преподавателями из справочника.")
                )
            }
        }
    }

    private func subtitle(for teacher: TeacherProfile) -> String {
        guard scope == .group,
              let subjects = groupStore.link(for: teacher.id)?.subjects,
              !subjects.isEmpty else {
            return "\(teacher.reviewCount) \(teacher.reviewCount.reviewWord)"
        }

        return subjects.joined(separator: " · ")
    }
}

private enum TeachersScope: String, CaseIterable, Identifiable {
    case all
    case group

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return "Все"
        case .group:
            return "Моя группа"
        }
    }
}

private enum TeachersSortOption: String, CaseIterable, Identifiable {
    case nameAscending
    case nameDescending
    case ratingAscending
    case ratingDescending
    case reviewsAscending
    case reviewsDescending

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending:
            return "По имени: А-Я"
        case .nameDescending:
            return "По имени: Я-А"
        case .ratingAscending:
            return "По рейтингу: сначала ниже"
        case .ratingDescending:
            return "По рейтингу: сначала выше"
        case .reviewsAscending:
            return "По отзывам: сначала меньше"
        case .reviewsDescending:
            return "По отзывам: сначала больше"
        }
    }

    var systemImage: String {
        switch self {
        case .nameAscending:
            return "textformat.abc"
        case .nameDescending:
            return "textformat.abc.dottedunderline"
        case .ratingAscending:
            return "star"
        case .ratingDescending:
            return "star.fill"
        case .reviewsAscending:
            return "text.bubble"
        case .reviewsDescending:
            return "text.bubble.fill"
        }
    }

    func sorted(_ teachers: [TeacherProfile]) -> [TeacherProfile] {
        teachers.sorted { lhs, rhs in
            switch self {
            case .nameAscending:
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
            case .nameDescending:
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedDescending
            case .ratingAscending:
                if lhs.isUnrated != rhs.isUnrated {
                    return !lhs.isUnrated
                }
                if lhs.averageRating != rhs.averageRating {
                    return lhs.averageRating < rhs.averageRating
                }
                if lhs.reviewCount != rhs.reviewCount {
                    return lhs.reviewCount < rhs.reviewCount
                }
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
            case .ratingDescending:
                if lhs.isUnrated != rhs.isUnrated {
                    return !lhs.isUnrated
                }
                if lhs.averageRating != rhs.averageRating {
                    return lhs.averageRating > rhs.averageRating
                }
                if lhs.reviewCount != rhs.reviewCount {
                    return lhs.reviewCount > rhs.reviewCount
                }
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
            case .reviewsAscending:
                if lhs.isUnrated != rhs.isUnrated {
                    return !lhs.isUnrated
                }
                if lhs.reviewCount != rhs.reviewCount {
                    return lhs.reviewCount < rhs.reviewCount
                }
                if lhs.averageRating != rhs.averageRating {
                    return lhs.averageRating < rhs.averageRating
                }
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
            case .reviewsDescending:
                if lhs.isUnrated != rhs.isUnrated {
                    return !lhs.isUnrated
                }
                if lhs.reviewCount != rhs.reviewCount {
                    return lhs.reviewCount > rhs.reviewCount
                }
                if lhs.averageRating != rhs.averageRating {
                    return lhs.averageRating > rhs.averageRating
                }
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending
            }
        }
    }
}

private final class TeachersListSlice {
    struct Source {
        let teachers: [TeacherProfile]
        let revision: Int
        let scope: TeachersScope
        let groupLinks: [Int: GroupTeacherLink]
        let groupRevision: Int

        var scopedTeachers: [TeacherProfile] {
            switch scope {
            case .all:
                return teachers
            case .group:
                return teachers.filter { groupLinks[$0.id] != nil }
            }
        }

        var scopeKey: ScopeKey {
            ScopeKey(
                revision: revision,
                groupRevision: scope == .group ? groupRevision : 0,
                scope: scope
            )
        }
    }

    struct ScopeKey: Equatable {
        let revision: Int
        let groupRevision: Int
        let scope: TeachersScope
    }

    private struct SortKey: Equatable {
        let scope: ScopeKey
        let departmentID: TeacherDepartment.ID?
        let sortOption: TeachersSortOption
    }

    private var catalogKey: ScopeKey?
    private var catalog = TeacherDepartmentCatalog(teachers: [])

    private var sortKey: SortKey?
    private var sorted: [TeacherProfile] = []

    private var filterQuery: String?
    private var filtered: [TeacherProfile] = []

    func teachers(
        from source: Source,
        departmentID: TeacherDepartment.ID?,
        sortOption: TeachersSortOption,
        query: String
    ) -> [TeacherProfile] {
        let sortKey = SortKey(
            scope: source.scopeKey,
            departmentID: departmentID,
            sortOption: sortOption
        )

        if self.sortKey != sortKey {
            self.sortKey = sortKey
            var teachers = source.scopedTeachers
            if let departmentID {
                teachers = teachers.filter { $0.departmentID == departmentID }
            }
            sorted = sortOption.sorted(teachers)
            filterQuery = nil
            filtered = []
        }

        guard !query.isEmpty else { return sorted }
        guard filterQuery != query else { return filtered }

        filterQuery = query
        filtered = sorted.filter { $0.fullName.localizedCaseInsensitiveContains(query) }
        return filtered
    }

    func departments(from source: Source) -> TeacherDepartmentCatalog {
        let key = source.scopeKey
        if catalogKey != key {
            catalogKey = key
            catalog = TeacherDepartmentCatalog(teachers: source.scopedTeachers)
        }
        return catalog
    }
}

private struct GroupTeachersRatingSummaryCard: View {
    let average: Double
    let reviewsCount: Int

    @ScaledMetric(relativeTo: .largeTitle) private var averageFontSize: CGFloat = 34
    @ScaledMetric(relativeTo: .subheadline) private var starSize: CGFloat = 15

    private var averageText: String {
        average.formatted(.number.precision(.fractionLength(1)))
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                ratingColumn(starsBelowNumber: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                reviewsColumn
            }

            HStack(alignment: .center, spacing: 16) {
                ratingColumn(starsBelowNumber: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                reviewsColumn
            }

            VStack(alignment: .leading, spacing: 8) {
                ratingColumn(starsBelowNumber: true)
                reviewsInline
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Средний рейтинг \(averageText) из 5, \(reviewsCount) \(reviewsCount.reviewWord)")
    }

    private func ratingColumn(starsBelowNumber: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Средний рейтинг")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if starsBelowNumber {
                VStack(alignment: .leading, spacing: 4) {
                    averageLabel
                    stars
                }
            } else {
                HStack(spacing: 10) {
                    averageLabel
                    stars
                }
            }
        }
    }

    private var averageLabel: some View {
        Text(averageText)
            .font(.system(size: averageFontSize, weight: .bold, design: .rounded))
            .foregroundStyle(.primary)
            .monospacedDigit()
            .fixedSize()
    }

    private var stars: some View {
        TeacherStarsView(rating: average, starSize: starSize)
            .fixedSize()
    }

    private var reviewsColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(reviewsCount)")
                .font(.headline)
                .foregroundStyle(.primary)
            Text(reviewsCount.reviewWord)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
    }

    private var reviewsInline: some View {
        Text("\(reviewsCount) \(reviewsCount.reviewWord)")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TeacherRowView: View {
    let teacher: TeacherProfile
    let subtitle: String
    let status: TeacherListStatus?
    let nameLineLimit: Int?

    private static let avatarSize: CGFloat = 50
    private static let avatarSpacing: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Self.avatarSpacing) {
                AvatarView(
                    url: teacher.avatarURL,
                    name: teacher.fullName,
                    size: Self.avatarSize
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text(teacher.fullName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(nameLineLimit)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .listRowSeparatorStartsHere()

                Spacer(minLength: 12)

                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(teacher.isUnrated ? .secondary : Color.accentColor)
                            .font(.caption)
                        Text(teacher.averageRatingText)
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }
                }
            }

            if let status {
                TeacherListStatusLine(status: status)
                    .padding(.leading, Self.avatarSize + Self.avatarSpacing)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct TeacherListStatusLine: View {
    let status: TeacherListStatus

    var body: some View {
        HStack(spacing: 6) {
            TeacherStatusGlyph(
                kind: status.isTeaching ? .teaching : .upcoming,
                color: status.type.color
            )

            text
                .font(.footnote)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.spokenText)
    }

    private var text: Text {
        let title = Text(status.title)
            .foregroundStyle(status.isTeaching ? Color.primary : Color.secondary)
        let rooms = status.roomsText
        guard !rooms.isEmpty else { return title }
        return title + Text("  ·  \(rooms)").foregroundStyle(.secondary)
    }
}

struct LinkedTeacherDetailView: View {
    let teacherID: TeacherProfile.ID

    @StateObject private var store = TeacherDirectoryStore()

    var body: some View {
        TeacherDetailView(teacherID: teacherID)
            .environmentObject(store)
    }
}

struct TeacherDetailView: View {
    let teacherID: TeacherProfile.ID
    
    @EnvironmentObject private var store: TeacherDirectoryStore
    @EnvironmentObject private var messagingStore: UserMessagingStore
    @StateObject private var scheduleStore: TeacherScheduleStore
    @StateObject private var ownReview: OwnTeacherReviewStore
    @State private var selectedTab: TeacherDetailTab = .reviews
    @State private var reviewComposer: TeacherReviewComposerSession?
    @State private var isShowingReviewLoginAlert = false
    @State private var isConfirmingReviewDeletion = false
    @State private var reviewNotice: TeacherReviewNotice?
    @State private var activeReportContext: ReportContext?
    @State private var reportSuccessMessage = "Спасибо, отзыв будет проверен модерацией."
    @State private var showReportSuccess = false
    @State private var createDraft = TeacherReviewContent.emptyDraft
    @State private var editDraft = TeacherReviewContent.emptyDraft
    @State private var createPhotos: PostPhotoAttachments?
    @State private var closingComposer: TeacherReviewComposerSession?
    @State private var commentsPresentation = CommentThreadPresentationBridge.Handle()
    @State private var didAttemptLoad = false
    @AppStorage("isLoggedIn") private var isLoggedIn = false
    @AppStorage("lastUserId") private var lastUserId = ""

    init(teacherID: TeacherProfile.ID) {
        self.teacherID = teacherID
        _scheduleStore = StateObject(wrappedValue: TeacherScheduleStore(teacherID: teacherID))
        _ownReview = StateObject(wrappedValue: OwnTeacherReviewStore(teacherID: teacherID))
        let reviewDraftKey = TextDrafts.key("teacherReview.\(teacherID)")
        self.reviewDraftKey = reviewDraftKey
        var createDraft = TeacherReviewContent.emptyDraft
        createDraft.text = TextDrafts.text(for: reviewDraftKey)
        _createDraft = State(initialValue: createDraft)
    }

    private let reviewDraftKey: TextDrafts.Key?
    
    private var teacher: TeacherProfile? {
        store.teacher(with: teacherID)
    }

    private var reviewIDs: [TeacherReview.ID] {
        teacher?.reviews.map(\.id) ?? []
    }

    private var canComposeReview: Bool {
        store.isDemo || (isLoggedIn && !lastUserId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    
    var body: some View {
        Group {
            if let teacher {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        TeacherHeroCard(teacher: teacher)
                        TeacherQuickActionsRow(teacher: teacher)
                        TeacherNowSection(
                            teacherName: teacher.shortName ?? teacher.fullName,
                            lessons: scheduleStore.lessons,
                            isKnown: scheduleStore.hasLoaded
                        )
                        TeacherTagsSection(
                            teacherID: teacher.id,
                            teacherName: teacher.shortName ?? teacher.fullName
                        )
                        TeacherAISummarySection(
                            teacher: teacher,
                            isLoading: store.isLoadingDetails(for: teacher.id),
                            onWriteReview: summaryWriteReviewAction
                        )
                        TeacherDetailsContentSection(
                            teacher: teacher,
                            isLoadingReviews: store.isLoadingDetails(for: teacher.id),
                            scheduleStore: scheduleStore,
                            selectedTab: $selectedTab,
                            ownReviewID: ownReview.review?.id,
                            onReportReview: { review in
                                activeReportContext = makeReviewReportContext(teacher: teacher, review: review)
                            },
                            makePhotoReportContext: { review, photo in
                                makeReviewPhotoReportContext(teacher: teacher, review: review, photo: photo)
                            },
                            onEditOwnReview: beginEditingReview,
                            onDeleteOwnReview: { isConfirmingReviewDeletion = true },
                            onOpenComments: { review in
                                commentsPresentation.present(
                                    source: ReviewCommentThreadSource(
                                        reviewID: review.id,
                                        teacherName: teacher.shortName ?? teacher.fullName,
                                        teacherAvatarURL: teacher.avatarURL
                                    ),
                                    blockedUserIDs: messagingStore.blockedUserIds
                                )
                            }
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 32)
                    .background(
                        CommentThreadPresentationBridge(handle: commentsPresentation)
                            .frame(width: 0, height: 0)
                    )
                }
                .winterBackground()
                .navigationTitle("Преподаватель")
                .navigationBarTitleDisplayMode(.inline)
                .onChange(of: createDraft.text) { _, newValue in
                    TextDrafts.save(newValue, for: reviewDraftKey)
                }
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        reviewToolbarControl
                    }
                }
                .sheet(item: $reviewComposer, onDismiss: finishComposing) { session in
                    TeacherReviewComposerView(
                        teacher: teacher,
                        mode: session.mode,
                        limits: ownReview.limits,
                        draft: session.mode == .create ? $createDraft : $editDraft,
                        photos: session.photos
                    ) { content, photoIDs in
                        switch session.mode {
                        case .create:
                            try await ownReview.create(content, photoIDs: photoIDs)
                            createDraft = .emptyDraft
                            TextDrafts.clear(reviewDraftKey)
                            createPhotos = nil
                        case .edit:
                            try await ownReview.update(content, photoIDs: photoIDs)
                        }
                    }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
                .alert("Удалить отзыв?", isPresented: $isConfirmingReviewDeletion) {
                    Button("Отмена", role: .cancel) {}
                    Button("Удалить", role: .destructive) {
                        deleteOwnReview()
                    }
                } message: {
                    Text(reviewDeletionWarning)
                }
                .alert(item: $reviewNotice) { notice in
                    Alert(
                        title: Text(notice.title),
                        message: Text(notice.message),
                        dismissButton: .cancel(Text("Понятно"))
                    )
                }
                .sheet(item: $activeReportContext) { context in
                    ReportSheet(context: context) { _ in
                        reportSuccessMessage = context.successMessage
                        showReportSuccess = true
                    }
                }
                .alert("Жалоба отправлена", isPresented: $showReportSuccess) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(reportSuccessMessage)
                }
                .alert("Нужен вход в аккаунт", isPresented: $isShowingReviewLoginAlert) {
                    Button("Понятно", role: .cancel) {}
                } message: {
                    Text("Чтобы оставлять отзывы, войдите в профиль через приложение.")
                }
            } else if !didAttemptLoad || store.isLoadingDetails(for: teacherID) {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .winterBackground()
            } else {
                ContentUnavailableView {
                    Label("Преподаватель не найден", systemImage: "person.crop.circle.badge.exclamationmark")
                } description: {
                    Text(store.errorMessage ?? "Не удалось загрузить карточку преподавателя.")
                } actions: {
                    Button("Повторить") {
                        Task {
                            didAttemptLoad = false
                            await store.loadTeacherDetails(id: teacherID, forceRefresh: true)
                            didAttemptLoad = true
                        }
                    }
                }
            }
        }
        .task(id: teacherID) {
            await store.loadTeacherDetails(id: teacherID)
            didAttemptLoad = true
            await scheduleStore.loadSchedule(fallbackTeacher: teacher)
        }
        .task(id: reviewIDs) {
            guard !reviewIDs.isEmpty else { return }
            await ReviewSocialStore.shared.load(teacherID: teacherID, reviewIDs: reviewIDs)
        }
        .task(id: canComposeReview) {
            guard canComposeReview else { return }
            ownReview.attach(to: store)
            await ownReview.load()
        }
    }

    @ViewBuilder
    private var reviewToolbarControl: some View {
        if let review = ownReview.review {
            Menu {
                Button(action: beginEditingReview) {
                    Label("Изменить отзыв", systemImage: "pencil")
                    let allowance = editAllowanceText(for: ownReview.limits)
                    if !allowance.isEmpty {
                        Text(allowance)
                    }
                }
                .disabled(ownReview.isWriting)

                Button(role: .destructive) {
                    isConfirmingReviewDeletion = true
                } label: {
                    Label("Удалить отзыв", systemImage: "trash")
                }
                .disabled(ownReview.isWriting)
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .accessibilityLabel("Ваш отзыв")
            .accessibilityHint(review.editedAt == nil ? "Изменить или удалить" : "Изменён. Изменить или удалить")
        } else {
            Button(action: beginWritingReview) {
                Image(systemName: "square.and.pencil")
            }
            .disabled(ownReview.isWriting)
            .accessibilityLabel("Написать отзыв")
        }
    }

    private var summaryWriteReviewAction: (() -> Void)? {
        guard ownReview.review == nil, !ownReview.isWriting else { return nil }
        return beginWritingReview
    }

    private func beginWritingReview() {
        guard canComposeReview else {
            isShowingReviewLoginAlert = true
            return
        }
        if let block = ownReview.limits.activeCreateBlock() {
            reviewNotice = .createBlocked(block, cooldownHours: ownReview.limits.recreateCooldownHours)
            return
        }
        ownReview.attach(to: store)
        guard let uploader = ownReview.photoUploader else { return }
        let photos = createPhotos ?? PostPhotoAttachments(photos: [], uploader: uploader)
        createPhotos = photos
        reviewComposer = TeacherReviewComposerSession(mode: .create, photos: photos)
    }

    private func beginEditingReview() {
        guard let review = ownReview.review else { return }
        let limits = ownReview.limits
        guard limits.canEdit() else {
            reviewNotice = .editBlocked(limits)
            return
        }
        ownReview.attach(to: store)
        guard let uploader = ownReview.photoUploader else { return }
        editDraft = review.content
        reviewComposer = TeacherReviewComposerSession(
            mode: .edit(reviewID: review.id),
            photos: PostPhotoAttachments(photos: review.photos, uploader: uploader)
        )
        closingComposer = reviewComposer
    }

    private func finishComposing() {
        if let session = closingComposer, session.mode != .create {
            session.photos.discard()
        }
        closingComposer = nil
    }

    private func deleteOwnReview() {
        Task {
            do {
                try await ownReview.delete()
            } catch {
                guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
                reviewNotice = .failure(error, title: "Не удалось удалить отзыв")
            }
        }
    }

    private var reviewDeletionWarning: String {
        let hours = ownReview.limits.recreateCooldownHours
        let cooldown = hours > 0
            ? " Новый отзыв об этом преподавателе можно будет оставить через \(RussianPlural.counted(hours, "час", "часа", "часов"))."
            : ""
        return "Вместе с отзывом удалятся комментарии под ним." + cooldown
    }

    private func editAllowanceText(for limits: TeacherReviewLimits) -> String {
        if limits.editsLeft > 0, limits.editsPerDay > 0 {
            return "Можно ещё \(RussianPlural.counted(limits.editsLeft, "раз", "раза", "раз")) сегодня"
        }
        if let availableAt = limits.editAvailableAt, !limits.canEdit() {
            return "Снова можно \(RetryMomentFormatter.phrase(until: availableAt))"
        }
        return ""
    }

    private func makeReviewReportContext(teacher: TeacherProfile, review: TeacherReview) -> ReportContext {
        ReportContext(
            subject: "Жалоба на отзыв преподавателя",
            locationType: "teacher_review",
            locationId: String(review.id),
            metadata: reviewReportMetadata(teacher: teacher, review: review, screen: "teacher_detail_reviews"),
            descriptionPlaceholder: "Опишите, что не так с этим отзывом...",
            footerText: "Жалоба отправит отзыв на проверку модерацией.",
            successMessage: "Спасибо, отзыв будет проверен модерацией."
        )
    }

    private func makeReviewPhotoReportContext(
        teacher: TeacherProfile,
        review: TeacherReview,
        photo: PostPhoto
    ) -> ReportContext {
        var metadata = reviewReportMetadata(teacher: teacher, review: review, screen: "teacher_review_photo_gallery")
        metadata["photo_id"] = .number(Double(photo.id))
        metadata["photo_url"] = .string(photo.fullURL.absoluteString)
        return ReportContext(
            subject: "Жалоба на фото в отзыве о преподавателе",
            locationType: "teacher_review",
            locationId: String(review.id),
            metadata: metadata,
            descriptionPlaceholder: "Опишите, что не так с этим фото...",
            footerText: "Жалоба отправит отзыв с этим фото на проверку модерацией.",
            successMessage: "Спасибо, отзыв будет проверен модерацией."
        )
    }

    private func reviewReportMetadata(teacher: TeacherProfile, review: TeacherReview, screen: String) -> [String: JSONValue] {
        let textPreview = displayedReviewText(for: review)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            "teacher_id": .number(Double(teacher.id)),
            "teacher_name": .string(teacher.fullName),
            "review_id": .number(Double(review.id)),
            "review_author": .string(review.authorName),
            "review_rating": .number(Double(review.rating)),
            "review_text_preview": .string(String(textPreview.prefix(500))),
            "review_photo_urls": .array(review.photos.map { .string($0.fullURL.absoluteString) }),
            "screen": .string(screen)
        ]
    }

    private func displayedReviewText(for review: TeacherReview) -> String {
        guard let cacheKey = review.textCacheKey,
              let fullText = TeacherReviewTextCache.loadText(forKey: cacheKey),
              !fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return review.text
        }

        return fullText
    }
}

private enum TeacherDetailTab: String, CaseIterable, Identifiable {
    case reviews
    case lessons

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reviews:
            return "Отзывы"
        case .lessons:
            return "Занятия"
        }
    }
}

private struct TeacherHeroCard: View {
    let teacher: TeacherProfile
    @Environment(\.colorScheme) private var colorScheme
    
    private var phoneURL: URL? {
        guard let phone = teacher.phone else { return nil }
        let digits = phone.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return URL(string: "tel://\(digits)")
    }
    
    private var emailURL: URL? {
        guard let email = teacher.email else { return nil }
        return URL(string: "mailto:\(email)")
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 16) {
                AvatarView(
                    url: teacher.avatarURL,
                    name: teacher.fullName,
                    size: 92
                )
                .overlay {
                    if colorScheme == .light {
                        Circle()
                            .stroke(Color.white.opacity(0.7), lineWidth: 1)
                    }
                }
                .fullScreenPhoto(url: teacher.avatarURL, shape: .circle)
                
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(teacher.fullName)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)

                        if let department = TeacherDepartment(teacher.department) {
                            Text(department.title)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TeacherStarsView(rating: teacher.averageRating, starSize: 16)
                            
                            Text(teacher.averageRatingText)
                                .font(.headline)
                                .foregroundStyle(.primary)
                        }
                        
                        Text("\(teacher.reviewCount) \(teacher.reviewCount.reviewWord)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            
            if let description = teacher.description, !description.isEmpty {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            if teacher.phone != nil || teacher.email != nil {
                VStack(spacing: 0) {
                    if let phone = teacher.phone {
                        TeacherContactRow(
                            icon: "phone.fill",
                            tint: .green,
                            title: "Телефон",
                            value: phone,
                            destination: phoneURL
                        )
                    }
                    
                    if teacher.phone != nil, teacher.email != nil {
                        Divider()
                            .padding(.leading, 44)
                    }
                    
                    if let email = teacher.email {
                        TeacherContactRow(
                            icon: "envelope.fill",
                            tint: .blue,
                            title: "Почта",
                            value: email,
                            destination: emailURL
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(UIColor.quaternarySystemFill))
                )
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        }
        .overlay {
            if colorScheme == .light {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.65), lineWidth: 1)
            }
        }
        .shadow(color: Color.black.opacity(0.06), radius: 18, x: 0, y: 10)
    }
}

private struct TeacherContactRow: View {
    let icon: String
    let tint: Color
    let title: String
    let value: String
    let destination: URL?
    
    var body: some View {
        Group {
            if let destination {
                Link(destination: destination) {
                    rowContent
                }
            } else {
                rowContent
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 12)
    }
    
    private var rowContent: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 20)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                
                Text(value)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
            }
            
            Spacer()
            
            if destination != nil {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

private struct TeacherDetailsContentSection: View {
    let teacher: TeacherProfile
    let isLoadingReviews: Bool
    @ObservedObject var scheduleStore: TeacherScheduleStore
    @Binding var selectedTab: TeacherDetailTab
    let ownReviewID: TeacherReview.ID?
    let onReportReview: (TeacherReview) -> Void
    let makePhotoReportContext: (TeacherReview, PostPhoto) -> ReportContext
    let onEditOwnReview: () -> Void
    let onDeleteOwnReview: () -> Void
    let onOpenComments: (TeacherReview) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TeacherDetailsTabPicker(selectedTab: $selectedTab)

            if selectedTab == .reviews {
                TeacherReviewsSection(
                    teacher: teacher,
                    isLoading: isLoadingReviews,
                    ownReviewID: ownReviewID,
                    onReportReview: onReportReview,
                    makePhotoReportContext: makePhotoReportContext,
                    onEditOwnReview: onEditOwnReview,
                    onDeleteOwnReview: onDeleteOwnReview,
                    onOpenComments: onOpenComments
                )
            } else {
                TeacherLessonsSection(
                    teacherName: teacher.shortName ?? teacher.fullName,
                    lessons: scheduleStore.lessons,
                    isLoading: scheduleStore.isLoading && scheduleStore.lessons.isEmpty,
                    errorMessage: scheduleStore.errorMessage
                )
            }
        }
    }
}

private struct TeacherDetailsTabPicker: View {
    @Binding var selectedTab: TeacherDetailTab

    var body: some View {
        HStack(spacing: 10) {
            ForEach(TeacherDetailTab.allCases) { tab in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selectedTab == tab ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(selectedTab == tab ? Color.accentColor : Color(UIColor.secondarySystemGroupedBackground))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct TeacherReviewsSection: View {
    let teacher: TeacherProfile
    let isLoading: Bool
    let ownReviewID: TeacherReview.ID?
    let onReportReview: (TeacherReview) -> Void
    let makePhotoReportContext: (TeacherReview, PostPhoto) -> ReportContext
    let onEditOwnReview: () -> Void
    let onDeleteOwnReview: () -> Void
    let onOpenComments: (TeacherReview) -> Void

    @AppStorage("teacherReviewsSort") private var sortOption: TeacherReviewsSortOption = .newest

    private var orderedReviews: [TeacherReview] {
        let sorted = sortOption.sorted(teacher.reviews)
        guard let ownReviewID,
              let own = sorted.first(where: { $0.id == ownReviewID }) else {
            return sorted
        }
        return [own] + sorted.filter { $0.id != ownReviewID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if teacher.reviews.count > 1 {
                    sortMenu
                }

                Spacer()
                
                Text("\(teacher.reviewCount) \(teacher.reviewCount.reviewWord)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            
            if isLoading && !teacher.hasLoadedDetails {
                HStack {
                    Spacer()
                    ProgressView("Загружаем отзывы")
                    Spacer()
                }
                .padding(.vertical, 16)
            } else if teacher.reviews.isEmpty {
                Text("Пока нет опубликованных отзывов.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color(UIColor.secondarySystemGroupedBackground))
                    )
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(orderedReviews) { review in
                        TeacherReviewCard(
                            review: review,
                            isOwn: review.id == ownReviewID,
                            onReport: {
                                onReportReview(review)
                            },
                            makePhotoReportContext: { photo in
                                makePhotoReportContext(review, photo)
                            },
                            onEdit: onEditOwnReview,
                            onDelete: onDeleteOwnReview,
                            onOpenComments: {
                                onOpenComments(review)
                            }
                        )
                    }
                }
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Сортировка отзывов", selection: $sortOption) {
                ForEach(TeacherReviewsSortOption.allCases) { option in
                    Label(option.title, systemImage: option.systemImage)
                        .tag(option)
                }
            }
        } label: {
            Label(sortOption.shortTitle, systemImage: "arrow.up.arrow.down")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityLabel("Сортировка отзывов")
        .accessibilityValue(sortOption.title)
    }
}

private enum TeacherReviewsSortOption: String, CaseIterable, Identifiable {
    case newest
    case oldest
    case ratingDescending
    case ratingAscending

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: return "Сначала новые"
        case .oldest: return "Сначала старые"
        case .ratingDescending: return "Сначала положительные"
        case .ratingAscending: return "Сначала отрицательные"
        }
    }

    var shortTitle: String {
        switch self {
        case .newest: return "Новые"
        case .oldest: return "Старые"
        case .ratingDescending: return "Положительные"
        case .ratingAscending: return "Отрицательные"
        }
    }

    var systemImage: String {
        switch self {
        case .newest: return "clock"
        case .oldest: return "clock.arrow.circlepath"
        case .ratingDescending: return "hand.thumbsup"
        case .ratingAscending: return "hand.thumbsdown"
        }
    }

    func sorted(_ reviews: [TeacherReview]) -> [TeacherReview] {
        reviews.sorted { lhs, rhs in
            switch self {
            case .newest:
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return lhs.id > rhs.id
            case .oldest:
                if lhs.date != rhs.date { return lhs.date < rhs.date }
                return lhs.id < rhs.id
            case .ratingDescending, .ratingAscending:
                if lhs.rating != rhs.rating {
                    return self == .ratingDescending ? lhs.rating > rhs.rating : lhs.rating < rhs.rating
                }
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return lhs.id > rhs.id
            }
        }
    }
}

private struct TeacherLessonsSection: View {
    let teacherName: String
    let lessons: [TeacherLesson]
    let isLoading: Bool
    let errorMessage: String?

    private struct LessonDay: Identifiable {
        let date: Date
        let lessons: [TeacherLesson]

        var id: Date { date }
    }

    private var days: [LessonDay] {
        let byDate = Dictionary(grouping: lessons) { $0.date }

        return byDate
            .keys
            .sorted()
            .map { LessonDay(date: $0, lessons: byDate[$0] ?? []) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Spacer()

                if !lessons.isEmpty {
                    Text(RussianPlural.counted(lessons.count, "занятие", "занятия", "занятий"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if isLoading {
                HStack {
                    Spacer()
                    ProgressView("Загружаем занятия")
                    Spacer()
                }
                .padding(.vertical, 16)
            } else if lessons.isEmpty {
                emptyState
            } else {
                if let errorMessage, !errorMessage.isEmpty {
                    Label(errorMessage, systemImage: "wifi.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ForEach(days) { day in
                    dayGroup(day)
                }

                Text("Пары — из общего расписания на 3 недели вперёд, зачёты, экзамены и консультации — из расписания сессии.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Для этого преподавателя пока нет ближайших занятий.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if let errorMessage, !errorMessage.isEmpty {
                Label(errorMessage, systemImage: "wifi.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        )
    }

    private static let sessionOrder: [LessonType] = [.exam, .credit, .consultation]

    static func dayCountText(_ lessons: [TeacherLesson]) -> Text {
        var parts: [Text] = []
        let pairs = lessons.filter { !$0.type.isSessionEvent }.count
        if pairs > 0 {
            parts.append(Text(RussianPlural.counted(pairs, "пара", "пары", "пар")))
        }
        for type in sessionOrder {
            let count = lessons.filter { $0.type == type }.count
            guard count > 0, var title = type.sessionCountText(count) else { continue }
            if parts.isEmpty { title = title.prefix(1).uppercased() + title.dropFirst() }
            parts.append(Text(title).foregroundStyle(type.color))
        }
        guard var line = parts.first else { return Text("") }
        for part in parts.dropFirst() {
            line = line + Text("  ·  ") + part
        }
        return line
    }

    private func dayGroup(_ day: LessonDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(Formatters.dayTitle(for: day.date))
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                Self.dayCountText(day.lessons)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(day.lessons.enumerated()), id: \.element.id) { index, lesson in
                    NavigationLink {
                        TeacherLessonDetailView(lesson: lesson, teacherName: teacherName)
                    } label: {
                        TeacherLessonRow(lesson: lesson)
                    }
                    .buttonStyle(TeacherLessonRowButtonStyle())

                    if index < day.lessons.count - 1 {
                        Divider()
                            .padding(.leading, 81)
                    }
                }
            }
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

private struct TeacherReviewCard: View {
    let review: TeacherReview
    let isOwn: Bool
    let onReport: () -> Void
    let makePhotoReportContext: (PostPhoto) -> ReportContext
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onOpenComments: () -> Void
    @ObservedObject private var social = ReviewSocialStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var expandedText: String?
    @State private var hasAttemptedFullTextLoad = false
    @State private var hasLoadedFullText = false
    @State private var isLiftedIntoMenu = false
    @State private var cardAnchor = CardMenuAnchorHandle()
    @State private var reactionsBar = ReactionsBarHandle()
    @State private var press = CardMenuPress()
    @StateObject private var photoGallery = PhotoGalleryPresentation()
    @State private var isPressed = false
    @State private var pressedScale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cornerRadius: CGFloat = 22

    @ViewBuilder
    private var authorLine: some View {
        let name = Text(review.authorName)
            .font(.headline)
            .foregroundStyle(.primary)

        if isOwn {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    name.fixedSize()
                    ownReviewBadge
                }
                VStack(alignment: .leading, spacing: 6) {
                    name
                    ownReviewBadge
                }
            }
        } else {
            name
        }
    }

    private var ownReviewBadge: some View {
        Text("Ваш отзыв")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
    }

    private var canReact: Bool {
        APIClient.shared.authenticatedUserId != nil
    }

    private var displayedText: String {
        expandedText ?? review.text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        authorLine

                        if let title = review.title, !title.isEmpty {
                            Text(title)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                
                    Spacer(minLength: 8)
                
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(review.date, format: .dateTime
                            .locale(Locale(identifier: "ru_RU"))
                            .day()
                            .month(.wide)
                            .year()
                        )

                        if review.editedAt != nil {
                            Text("изменён")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            
                TeacherStarsView(rating: Double(review.rating), starSize: 12)

                if !review.photos.isEmpty {
                    PostPhotoMosaic(photos: review.photos, gallery: photoGallery)
                }

                TeacherReviewBodyText(text: displayedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(expandedText == nil ? "preview" : "full")
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .top)),
                        removal: .opacity
                    ))

                if review.hasHiddenText {
                    Button(expandedText == nil ? "Читать полностью" : "Свернуть") {
                        toggleExpandedText()
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.blue)

                    if hasAttemptedFullTextLoad, expandedText == nil, !hasLoadedFullText {
                        Text("Полный текст отзыва пока недоступен.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if showsReactions {
                    reactions
                }
            }
            .padding(18)

            CommentsFooterRow(
                count: social.count(for: review.id),
                contentInset: 18,
                action: onOpenComments
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        )
        .overlay {
            if colorScheme == .light {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.45), lineWidth: 1)
            }
        }
        .background(CardMenuAnchor(handle: cardAnchor))
        .reactionDoubleTap(
            isEnabled: canReact,
            mine: { [social, reviewID = review.id] in social.mine(for: reviewID) },
            toggle: { [social, reviewID = review.id] in social.toggleReaction($0, reviewID: reviewID) }
        )
        .opacity(cardOpacity)
        .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
        .gesture(CardMenuLongPress(onTouchChanged: handleTouch, onBegan: presentMenu))
        .accessibilityAction(named: "Действия") { presentMenu() }
        .animation(.easeInOut(duration: 0.24), value: expandedText != nil)
        .photoGallery(
            photoGallery,
            photos: review.photos.map(\.galleryPhoto),
            header: PhotoViewerHeader(
                title: review.authorName,
                subtitle: review.date.formatted(.dateTime
                    .locale(Locale(identifier: "ru_RU"))
                    .day()
                    .month(.wide)
                    .year()
                )
            ),
            makeReportContext: isOwn ? nil : { galleryPhoto in
                review.photos.first { $0.galleryPhoto.id == galleryPhoto.id }.map(makePhotoReportContext)
            }
        )
    }

    private var showsAddReactionButton: Bool {
        canReact && social.areReactionsKnown(for: review.id) && social.reactions(for: review.id).isEmpty
    }

    private var showsReactions: Bool {
        !social.reactions(for: review.id).isEmpty || showsAddReactionButton
    }

    private var reactions: some View {
        ReactionsBar(
            reactions: social.reactions(for: review.id),
            isInteractive: canReact,
            showsAddButton: showsAddReactionButton,
            handle: reactionsBar,
            onToggle: { key in
                social.toggleReaction(key, reviewID: review.id)
            },
            onAddReaction: { presentMenu() }
        )
    }

    private var cardOpacity: Double {
        if isLiftedIntoMenu { return 0 }
        return isPressed && reduceMotion ? 0.7 : 1
    }

    private func handleTouch(_ isDown: Bool) {
        guard isDown else {
            press.cancel()
            guard isPressed else { return }
            withAnimation(CardMenuPress.releaseAnimation) {
                isPressed = false
            }
            return
        }
        guard !isLiftedIntoMenu else { return }
        press.touchBegan(capture: { [cardAnchor] in
            cardAnchor.view?.makeCapture(cornerRadius: Self.cornerRadius)
        }, start: { capture in
            pressedScale = CardMenuPress.pressedScale(for: capture.frameInWindow.size)
            withAnimation(CardMenuPress.pressAnimation) {
                isPressed = true
            }
        })
    }

    private func presentMenu() {
        let scale = isPressed && !reduceMotion ? pressedScale : 1
        guard let anchor = cardAnchor.view,
              let window = anchor.window,
              let capture = press.takeCapture() ?? anchor.makeCapture(cornerRadius: Self.cornerRadius) else {
            return
        }

        var actions: [ChatContextMenuAction] = [
            ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = displayedText
            }
        ]
        if isOwn {
            actions.append(ChatContextMenuAction(title: "Изменить", systemImage: "pencil", handler: onEdit))
            actions.append(ChatContextMenuAction(title: "Удалить", systemImage: "trash", isDestructive: true, handler: onDelete))
        } else {
            actions.append(ChatContextMenuAction(
                title: "Пожаловаться",
                systemImage: "exclamationmark.bubble",
                isDestructive: true,
                handler: onReport
            ))
        }

        let reviewID = review.id
        let social = social
        let reactionsBar = reactionsBar
        let reactions: ChatContextMenuReactions? = canReact
            ? ChatContextMenuReactions(
                quick: ChatReactionCatalog.quick,
                extra: ChatReactionCatalog.extra,
                chosen: social.mine(for: reviewID).map(ChatReactionCatalog.display(for:)),
                onSelect: { emoji, flight in
                    social.toggleReaction(emoji, reviewID: reviewID)
                    guard let flight else { return }
                    if let bar = reactionsBar.view {
                        bar.land(flight, key: ChatReactionCatalog.canonical(emoji))
                    } else {
                        flight.dissolve()
                    }
                }
            )
            : nil

        ChatMessageContextMenu.present(
            in: window,
            source: .card(
                capture,
                pressedScale: scale,
                setSourceHidden: { hidden in
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        isLiftedIntoMenu = hidden
                        isPressed = false
                    }
                },
                currentFrameInWindow: { [weak anchor] in
                    guard let anchor, let window = anchor.window else { return nil }
                    return anchor.convert(anchor.bounds, to: window)
                }
            ),
            reactions: reactions,
            actions: actions
        )
    }

    private func toggleExpandedText() {
        if expandedText != nil {
            withAnimation(.easeInOut(duration: 0.24)) {
                expandedText = nil
            }
            return
        }

        hasAttemptedFullTextLoad = true

        guard let cacheKey = review.textCacheKey,
              let fullText = TeacherReviewTextCache.loadText(forKey: cacheKey),
              !fullText.isEmpty else {
            return
        }

        withAnimation(.easeInOut(duration: 0.24)) {
            expandedText = fullText
        }
        hasLoadedFullText = true
    }
}

private struct TeacherReviewBodyText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> MentionLabel {
        let label = MentionLabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.adjustsFontForContentSizeCategory = true
        label.font = .preferredFont(forTextStyle: .body)
        label.textColor = .label
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ uiView: MentionLabel, context: Context) {
        uiView.setTextWithMentions(text.precomposedStringWithCanonicalMapping)
    }
}

private struct TeacherReviewComposerSession: Identifiable {
    let id = UUID()
    let mode: TeacherReviewComposerMode
    let photos: PostPhotoAttachments
}

private enum TeacherReviewComposerMode: Identifiable, Equatable {
    case create
    case edit(reviewID: Int)

    var id: String {
        switch self {
        case .create: return "create"
        case let .edit(reviewID): return "edit-\(reviewID)"
        }
    }
}

private struct TeacherReviewNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String

    static func createBlocked(_ block: TeacherReviewLimits.CreateBlock, cooldownHours: Int) -> TeacherReviewNotice {
        let when = RetryMomentFormatter.phrase(until: block.availableAt)
        switch block.reason {
        case .recentlyDeleted:
            return TeacherReviewNotice(
                title: "Отзыв недавно удалён",
                message: "После удаления новый отзыв об этом преподавателе можно оставить через "
                    + "\(RussianPlural.counted(cooldownHours, "час", "часа", "часов")) — \(when)."
            )
        case .dailyLimit:
            return TeacherReviewNotice(
                title: "На сегодня всё",
                message: "Лимит новых отзывов на сегодня исчерпан. Следующий можно оставить \(when)."
            )
        }
    }

    static func editBlocked(_ limits: TeacherReviewLimits) -> TeacherReviewNotice {
        TeacherReviewNotice(
            title: "Правки на сегодня закончились",
            message: TeacherReviewAuthoringError
                .editLimit(limit: limits.editsPerDay, availableAt: limits.editAvailableAt)
                .localizedDescription
        )
    }

    static func failure(_ error: Error, title: String) -> TeacherReviewNotice {
        TeacherReviewNotice(title: title, message: error.localizedDescription)
    }
}

extension TeacherReviewContent {
    static let emptyDraft = TeacherReviewContent(text: "", rating: 5, isAnonymous: false)
}

private struct TeacherReviewComposerView: View {
    let teacher: TeacherProfile
    let mode: TeacherReviewComposerMode
    let limits: TeacherReviewLimits
    @Binding var draft: TeacherReviewContent
    @ObservedObject var photos: PostPhotoAttachments
    let onSubmit: (TeacherReviewContent, [Int]) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @StateObject private var photoGallery = PhotoGalleryPresentation()
    @State private var photoPicker = PhotoAttachmentPicker()
    @State private var original: TeacherReviewContent?

    private let characterLimit = 4000

    private var isEditing: Bool { mode != .create }

    private var textBinding: Binding<String> {
        Binding(
            get: { draft.text },
            set: { newValue in
                if newValue.count <= characterLimit {
                    draft.text = newValue
                }
            }
        )
    }

    private var hasChanges: Bool {
        guard let original else { return true }
        return draft.normalized != original.normalized || photos.hasChanges
    }

    private var isSubmitDisabled: Bool {
        draft.normalized.text.isEmpty
            || isSubmitting
            || (isEditing && (!hasChanges || !limits.canEdit()))
    }

    private var editAllowanceFooter: String? {
        guard isEditing, limits.editsPerDay > 0 else { return nil }
        if !limits.canEdit(), let availableAt = limits.editAvailableAt {
            return "Правки на сегодня закончились. Следующая — \(RetryMomentFormatter.phrase(until: availableAt))."
        }
        return "Отзыв можно менять \(RussianPlural.counted(limits.editsPerDay, "раз", "раза", "раз")) в сутки. "
            + "Сегодня осталось: \(limits.editsLeft)."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(teacher.fullName)
                            .font(.headline)

                        Text("Поделитесь впечатлением о предмете, подаче материала и формате сдачи.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)

                    TeacherRatingPicker(rating: $draft.rating)
                } header: {
                    Text(isEditing ? "Ваш отзыв" : "Новый отзыв")
                } footer: {
                    if !isEditing {
                        Text("Об одном преподавателе можно оставить один отзыв. Потом его можно изменить или удалить.")
                    }
                }

                Section("Публикация") {
                    Toggle("Отправить анонимно", isOn: $draft.isAnonymous)
                }

                Section {
                    ZStack(alignment: .topLeading) {
                        if draft.text.isEmpty {
                            Text("Что понравилось, к чему стоит быть готовым, как проходит предмет...")
                                .foregroundStyle(Color(UIColor.placeholderText))
                                .padding(.top, 8)
                                .padding(.leading, 5)
                        }

                        TextEditor(text: textBinding)
                            .frame(minHeight: 160)
                            .scrollContentBackground(.hidden)
                    }
                } header: {
                    Text("Текст")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(draft.text.count)/\(characterLimit) символов")
                        if let editAllowanceFooter {
                            Text(editAllowanceFooter)
                        }
                    }
                }

                Section {
                    PostPhotoStrip(
                        attachments: photos,
                        gallery: photoGallery,
                        onPickLibrary: { presenter in
                            photoPicker.selectionLimit = photos.remainingSlots
                            photoPicker.presentLibrary(from: presenter)
                        },
                        onPickCamera: { presenter in
                            photoPicker.presentCamera(from: presenter)
                        }
                    )
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                } header: {
                    Text("Фото")
                } footer: {
                    Text(photoFooter)
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .interactiveDismissDisabled(isSubmitting)
            .background(
                KeyboardDismissGestureView {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil,
                        from: nil,
                        for: nil
                    )
                }
            )
            .photoGallery(photoGallery, photos: photos.items.compactMap(\.galleryPhoto))
            .navigationTitle(isEditing ? "Изменить отзыв" : "Написать отзыв")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DismissToolbarItem(.cancel, isDisabled: isSubmitting, besidePrimaryAction: true) {
                    dismiss()
                }

                ToolbarItem(placement: .confirmationAction) {
                    if #available(iOS 26.0, *) {
                        Button {
                            Task {
                                await submitReview()
                            }
                        } label: {
                            if isSubmitting {
                                ProgressView()
                            } else {
                                Image(systemName: isEditing ? "checkmark" : "arrow.up")
                                    .symbolRenderingMode(.hierarchical)
                            }
                        }
                        .disabled(isSubmitDisabled)
                        .buttonStyle(.glassProminent)
                        .accessibilityLabel(isEditing ? "Сохранить" : "Отправить")
                    } else {
                        Button(isSubmitting ? "Сохраняем..." : (isEditing ? "Сохранить" : "Отправить")) {
                            Task {
                                await submitReview()
                            }
                        }
                        .disabled(isSubmitDisabled)
                    }
                }
            }
        }
        .onAppear {
            if isEditing, original == nil {
                original = draft
            }
            connectPhotoPicker()
        }
    }

    private var photoFooter: String {
        var lines = [
            "До \(PostPhoto.maxCount) фото. Первое — главное в карточке; порядок меняется перетаскиванием.",
            "Место съёмки и данные камеры не публикуются."
        ]
        if draft.isAnonymous, !photos.isEmpty {
            lines.append("Отзыв анонимный — проверьте, что на фото нет вас и ваших данных.")
        }
        return lines.joined(separator: " ")
    }

    private func connectPhotoPicker() {
        let photos = photos
        photoPicker.onPreparing = { count in
            photos.beginPreparing(count: count)
        }
        photoPicker.onPicked = { prepared in
            photos.add(prepared)
        }
        photoPicker.onFailure = { message in
            photos.failPreparing()
            errorMessage = message
        }
    }

    private func submitReview() async {
        let content = draft.normalized
        guard !content.text.isEmpty else { return }

        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let photoIDs = try await photos.uploadedPhotoIDs()
            do {
                try await onSubmit(content, photoIDs)
            } catch TeacherReviewAuthoringError.photoUnavailable {
                photos.invalidateUploads()
                try await onSubmit(content, try await photos.uploadedPhotoIDs())
            }
            dismiss()
        } catch {
            guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private final class KeyboardDismissGestureCoordinator: NSObject, UIGestureRecognizerDelegate {
    var action: () -> Void
    weak var installedWindow: UIWindow?
    
    private lazy var recognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        return recognizer
    }()
    
    init(action: @escaping () -> Void) {
        self.action = action
    }
    
    func installIfNeeded(from view: UIView) {
        guard let window = view.window else {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                self.installIfNeeded(from: view)
            }
            return
        }
        
        guard installedWindow !== window else { return }
        uninstall()
        window.addGestureRecognizer(recognizer)
        installedWindow = window
    }
    
    func uninstall() {
        installedWindow?.removeGestureRecognizer(recognizer)
        installedWindow = nil
    }
    
    @objc
    private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let window = installedWindow else { return }
        
        let location = recognizer.location(in: window)
        let hitView = window.hitTest(location, with: nil)
        
        guard !Self.isTextInputView(hitView) else { return }
        action()
    }
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
    
    private static func isTextInputView(_ view: UIView?) -> Bool {
        var current = view
        
        while let currentView = current {
            if currentView is UITextField || currentView is UITextView {
                return true
            }
            current = currentView.superview
        }
        
        return false
    }
}

private struct KeyboardDismissGestureView: UIViewRepresentable {
    let action: () -> Void

    typealias Coordinator = KeyboardDismissGestureCoordinator
    
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isHidden = true
        DispatchQueue.main.async {
            context.coordinator.installIfNeeded(from: view)
        }
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.action = action
        DispatchQueue.main.async {
            context.coordinator.installIfNeeded(from: uiView)
        }
    }
    
    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.uninstall()
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }
}

private struct TeacherRatingPicker: View {
    @Binding var rating: Int
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Оценка")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        rating = value
                    } label: {
                        Image(systemName: value <= rating ? "star.fill" : "star")
                            .font(.title3)
                            .foregroundStyle(value <= rating ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                }
                
                Spacer()
                
                Text("\(rating)/5")
                    .font(.headline)
                    .foregroundStyle(.primary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct TeacherStarsView: View {
    let rating: Double
    let starSize: CGFloat

    private var starsColor: Color {
        rating > 0 ? Color.accentColor : .secondary
    }
    
    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: symbolName(for: index))
                    .font(.system(size: starSize, weight: .semibold))
                    .foregroundStyle(starsColor)
            }
        }
    }
    
    private func symbolName(for index: Int) -> String {
        let value = Double(index)
        let rating = (self.rating * 10).rounded() / 10

        if rating >= value {
            return "star.fill"
        } else if rating >= value - 0.5 {
            return "star.leadinghalf.filled"
        } else {
            return "star"
        }
    }
}

private extension TeacherProfile {
    var isUnrated: Bool {
        averageRating <= 0
    }
}

private extension Int {
    var reviewWord: String {
        let lastTwo = self % 100
        let last = self % 10
        
        if lastTwo >= 11 && lastTwo <= 14 {
            return "отзывов"
        }
        
        switch last {
        case 1:
            return "отзыв"
        case 2, 3, 4:
            return "отзыва"
        default:
            return "отзывов"
        }
    }
}

struct TeachersListView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            TeachersListView()
        }
    }
}
