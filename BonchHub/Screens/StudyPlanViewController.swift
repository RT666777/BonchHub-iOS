import Combine
import SwiftUI
import UIKit

final class StudyPlanViewController: UIViewController {
    private let viewModel: StudyPlanViewModel
    private var cancellables = Set<AnyCancellable>()

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let searchController = UISearchController(searchResultsController: nil)
    private let refreshControl = UIRefreshControl()
    private lazy var dataSource = makeDataSource()

    private lazy var controlFilterItem: UIBarButtonItem = {
        let item = UIBarButtonItem(image: UIImage(systemName: Self.filterSymbol(for: .any)), menu: nil)
        item.accessibilityLabel = "Форма контроля"
        return item
    }()

    nonisolated private enum SectionID: Hashable, Sendable {
        case picker
        case summary
        case emptySelection
        case semester(course: Int, semester: Int)
        case freshness
    }

    nonisolated private enum ItemID: Hashable, Sendable {
        case picker
        case summary
        case emptySelection
        case subject(course: Int, semester: Int, code: String, name: String, occurrence: Int)
    }

    private enum ReuseID {
        static let picker = "picker"
        static let hosted = "hosted"
        static let hostedClear = "hostedClear"
        static let header = "header"
        static let footer = "footer"
    }

    private enum Layout {
        static let minimumRefreshDuration: TimeInterval = 0.4
        static let pickerSectionHeaderHeight: CGFloat = 8
    }

    private enum Placeholder: Equatable {
        case none
        case loading
        case failed(String)
        case empty
    }

    private struct SubjectRender: Equatable {
        let id: ItemID
        let subject: StudyPlanSubject
    }

    private struct SemesterRender: Equatable {
        let id: SectionID
        let title: String
        let stage: StudyPlanSemesterStage?
        let loadLine: String
        let rows: [SubjectRender]
    }

    private struct RenderState: Equatable {
        var placeholder: Placeholder = .loading
        var courses: [Int] = []
        var courseFilter: StudyPlanCourseFilter = .all
        var controlFilter: StudyPlanControlFilter = .any
        var query = ""
        var summary: StudyPlanSummary?
        var progress: StudyPlanProgress?
        var summaryTitle = ""
        var semesters: [SemesterRender] = []
        var freshness: String?
    }

    private var rendered: RenderState?
    private var semestersByID: [SectionID: SemesterRender] = [:]
    private var subjectsByID: [ItemID: StudyPlanSubject] = [:]
    private let summaryModel = StudyPlanSummaryModel()
    private var isOnScreen = false

    private var needsStateUpdate = false
    private var isUIUpdateScheduled = false
    private var refreshTask: Task<Void, Never>?

    init(userId: String) {
        viewModel = StudyPlanViewModel(userId: userId)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Учебный план"
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItem = controlFilterItem

        configureTableView()
        setContentScrollView(tableView, for: .top)
        configureSearch()
        bind()

        applyState()

        Task { await viewModel.loadInitialData() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
        guard isMovingFromParent else { return }
        refreshTask?.cancel()
        refreshTask = nil
        refreshControl.endRefreshing()
    }

    private func configureTableView() {
        tableView.dataSource = dataSource
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.allowsSelection = false
        tableView.keyboardDismissMode = .onDrag
        tableView.register(StudyPlanCoursePickerCell.self, forCellReuseIdentifier: ReuseID.picker)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: ReuseID.hosted)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: ReuseID.hostedClear)
        tableView.register(UITableViewHeaderFooterView.self, forHeaderFooterViewReuseIdentifier: ReuseID.header)
        tableView.register(UITableViewHeaderFooterView.self, forHeaderFooterViewReuseIdentifier: ReuseID.footer)

        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        tableView.refreshControl = refreshControl
    }

    private func configureSearch() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchBar.placeholder = "Дисциплина или код"
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }

    private func makeDataSource() -> UITableViewDiffableDataSource<SectionID, ItemID> {
        let source = UITableViewDiffableDataSource<SectionID, ItemID>(tableView: tableView) {
            [weak self] tableView, indexPath, itemID in
            guard let self, let state = rendered else { return UITableViewCell() }

            switch itemID {
            case .picker:
                let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.picker, for: indexPath)
                if let cell = cell as? StudyPlanCoursePickerCell {
                    cell.configure(courses: state.courses, selection: state.courseFilter)
                    cell.onSelect = { [weak self] filter in self?.viewModel.courseFilter = filter }
                }
                return cell

            case .summary:
                let summaryModel = summaryModel
                return hostedCell(for: indexPath) {
                    StudyPlanSummaryCard(model: summaryModel)
                }

            case .emptySelection:
                let viewModel = viewModel
                let cell = hostedCell(for: indexPath, reuseID: ReuseID.hostedClear) {
                    StudyPlanEmptySelectionView(
                        query: state.query,
                        canWidenCourse: state.courseFilter != .all,
                        canResetControl: state.controlFilter != .any,
                        onWidenCourse: { viewModel.courseFilter = .all },
                        onResetControl: { viewModel.controlFilter = .any }
                    )
                }
                cell.backgroundConfiguration = .clear()
                return cell

            case .subject:
                guard let subject = subjectsByID[itemID] else { return UITableViewCell() }
                return hostedCell(for: indexPath) {
                    StudyPlanSubjectRow(subject: subject)
                }
            }
        }
        source.defaultRowAnimation = .fade
        return source
    }

    private func hostedCell<Content: View>(
        for indexPath: IndexPath,
        reuseID: String = ReuseID.hosted,
        @ViewBuilder content: () -> Content
    ) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: reuseID, for: indexPath)
        cell.contentConfiguration = UIHostingConfiguration(content: content)
        return cell
    }

    private func bind() {
        viewModel.objectWillChange
            .sink { [weak self] in self?.setNeedsStateUpdate() }
            .store(in: &cancellables)
    }

    private func setNeedsStateUpdate() {
        needsStateUpdate = true
        guard !isUIUpdateScheduled else { return }
        isUIUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isUIUpdateScheduled = false
            applyPendingStateUpdate()
        }
    }

    private func applyPendingStateUpdate() {
        guard needsStateUpdate else { return }
        needsStateUpdate = false
        applyState()
    }

    private func applyState() {
        let state = makeRenderState()
        guard state != rendered else { return }
        let previous = rendered
        let previousSubjects = subjectsByID
        rendered = state
        semestersByID = Dictionary(uniqueKeysWithValues: state.semesters.map { ($0.id, $0) })
        subjectsByID = Dictionary(uniqueKeysWithValues: state.semesters.flatMap(\.rows).map { ($0.id, $0.subject) })

        if previous?.controlFilter != state.controlFilter || previous?.placeholder != state.placeholder {
            updateFilterItem(for: state)
        }
        if previous?.placeholder != state.placeholder {
            setNeedsUpdateContentUnavailableConfiguration()
        }
        applySnapshot(for: state, previous: previous, previousSubjects: previousSubjects)
    }

    private func makeRenderState() -> RenderState {
        var state = RenderState()
        state.placeholder = placeholder()
        guard state.placeholder == .none else { return state }

        let semesters = viewModel.visibleSemesters
        state.courses = viewModel.courses
        state.courseFilter = viewModel.courseFilter
        state.controlFilter = viewModel.controlFilter
        state.query = viewModel.query
        if state.query.isEmpty, !semesters.isEmpty {
            state.summary = StudyPlanSummary(semesters: semesters)
            state.progress = viewModel.progress
        }
        state.summaryTitle = viewModel.summaryTitle
        state.semesters = semesters.map { semester in
            SemesterRender(
                id: .semester(course: semester.course, semester: semester.semester),
                title: viewModel.title(of: semester),
                stage: viewModel.stage(of: semester),
                loadLine: StudyPlanSummary(semesters: [semester]).loadLine,
                rows: Self.rows(of: semester)
            )
        }
        state.freshness = viewModel.freshnessText
        return state
    }

    private static func rows(of semester: StudyPlanSemester) -> [SubjectRender] {
        var seen: [String: Int] = [:]
        return semester.subjects.map { subject in
            let occurrence = seen[subject.id, default: 0]
            seen[subject.id] = occurrence + 1
            let id = ItemID.subject(
                course: semester.course,
                semester: semester.semester,
                code: subject.code,
                name: subject.name,
                occurrence: occurrence
            )
            return SubjectRender(id: id, subject: subject)
        }
    }

    private func placeholder() -> Placeholder {
        guard viewModel.semesters.isEmpty else { return .none }
        if viewModel.isLoading { return .loading }
        if let message = viewModel.errorMessage { return .failed(message) }
        return .empty
    }

    private func applySnapshot(
        for state: RenderState,
        previous: RenderState?,
        previousSubjects: [ItemID: StudyPlanSubject]
    ) {
        var snapshot = makeSnapshot(for: state)

        guard let previous, previous.placeholder == .none, state.placeholder == .none else {
            updateSummary(to: state, animated: false)
            dataSource.applySnapshotUsingReloadData(snapshot)
            return
        }

        let isFilterChange = previous.courseFilter != state.courseFilter
            || previous.controlFilter != state.controlFilter
        let animates = isOnScreen && isFilterChange
        updateSummary(to: state, animated: animates && previous.summary != nil)

        let present = Set(dataSource.snapshot().itemIdentifiers)
        let changed = snapshot.itemIdentifiers.filter { id in
            present.contains(id) && contentChanged(for: id, from: previous, to: state, previousSubjects: previousSubjects)
        }
        snapshot.reconfigureItems(changed)

        dataSource.apply(snapshot, animatingDifferences: animates)
        refreshVisibleSectionViews()
    }

    private func makeSnapshot(for state: RenderState) -> NSDiffableDataSourceSnapshot<SectionID, ItemID> {
        var snapshot = NSDiffableDataSourceSnapshot<SectionID, ItemID>()
        guard state.placeholder == .none else { return snapshot }

        if state.courses.count > 1 {
            snapshot.appendSections([.picker])
            snapshot.appendItems([.picker], toSection: .picker)
        }

        if state.semesters.isEmpty {
            snapshot.appendSections([.emptySelection])
            snapshot.appendItems([.emptySelection], toSection: .emptySelection)
        } else {
            if state.summary != nil {
                snapshot.appendSections([.summary])
                snapshot.appendItems([.summary], toSection: .summary)
            }
            for semester in state.semesters {
                snapshot.appendSections([semester.id])
                snapshot.appendItems(semester.rows.map(\.id), toSection: semester.id)
            }
        }

        if state.freshness != nil {
            snapshot.appendSections([.freshness])
        }
        return snapshot
    }

    private func contentChanged(
        for id: ItemID,
        from previous: RenderState,
        to state: RenderState,
        previousSubjects: [ItemID: StudyPlanSubject]
    ) -> Bool {
        switch id {
        case .picker:
            return previous.courses != state.courses || previous.courseFilter != state.courseFilter
        case .summary:
            return false
        case .emptySelection:
            return previous.query != state.query
                || previous.courseFilter != state.courseFilter
                || previous.controlFilter != state.controlFilter
        case .subject:
            return previousSubjects[id] != subjectsByID[id]
        }
    }

    private func updateSummary(to state: RenderState, animated: Bool) {
        guard let summary = state.summary,
              summary != summaryModel.summary || state.progress != summaryModel.progress else { return }
        let apply = { [summaryModel] in
            summaryModel.summary = summary
            summaryModel.progress = state.progress
        }
        if animated {
            withAnimation(.easeInOut(duration: 0.35), apply)
        } else {
            apply()
        }
    }

    private func refreshVisibleSectionViews() {
        for section in 0..<tableView.numberOfSections {
            guard let sectionID = dataSource.sectionIdentifier(for: section) else { continue }
            if let header = tableView.headerView(forSection: section) {
                configureHeader(header, for: sectionID)
            }
            if let footer = tableView.footerView(forSection: section) {
                configureFooter(footer, for: sectionID)
            }
        }
    }

    private func headerContent(for sectionID: SectionID) -> (text: String, stage: StudyPlanSemesterStage?)? {
        switch sectionID {
        case .summary:
            return rendered.map { ($0.summaryTitle, nil) }
        case .semester:
            return semestersByID[sectionID].map { ($0.title, $0.stage) }
        case .picker, .emptySelection, .freshness:
            return nil
        }
    }

    private func footerText(for sectionID: SectionID) -> String? {
        switch sectionID {
        case .semester:
            return semestersByID[sectionID]?.loadLine
        case .freshness:
            return rendered?.freshness
        case .picker, .summary, .emptySelection:
            return nil
        }
    }

    private func configureHeader(_ header: UITableViewHeaderFooterView, for sectionID: SectionID) {
        guard let (text, stage) = headerContent(for: sectionID) else { return }
        var content = header.defaultContentConfiguration()
        content.text = text
        content.prefersSideBySideTextAndSecondaryText = true
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.secondaryTextProperties.adjustsFontForContentSizeCategory = true
        switch stage {
        case .current:
            content.secondaryText = "Сейчас"
            content.secondaryTextProperties.color = .tintColor
        case .past:
            content.secondaryText = "Пройден"
            content.secondaryTextProperties.color = .tertiaryLabel
        case .upcoming, nil:
            content.secondaryText = nil
        }
        header.contentConfiguration = content
    }

    private func configureFooter(_ footer: UITableViewHeaderFooterView, for sectionID: SectionID) {
        var content = UIListContentConfiguration.footer()
        content.text = footerText(for: sectionID)
        footer.contentConfiguration = content
    }

    private static func filterSymbol(for filter: StudyPlanControlFilter) -> String {
        filter == .any ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
    }

    private func updateFilterItem(for state: RenderState) {
        controlFilterItem.isHidden = state.placeholder != .none
        controlFilterItem.image = UIImage(systemName: Self.filterSymbol(for: state.controlFilter))

        let actions = StudyPlanControlFilter.allCases.map { filter in
            let action = UIAction(
                title: filter.title,
                image: UIImage(systemName: filter.systemImage),
                state: filter == state.controlFilter ? .on : .off
            ) { [weak self] _ in
                self?.viewModel.controlFilter = filter
            }
            return action.keepingVisibleImage()
        }
        controlFilterItem.menu = UIMenu(title: "Форма контроля", children: actions)
    }

    override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
        contentUnavailableConfiguration = makeContentUnavailableConfiguration()
    }

    private func makeContentUnavailableConfiguration() -> UIContentUnavailableConfiguration? {
        switch rendered?.placeholder ?? .loading {
        case .none:
            return nil

        case .loading:
            var config = UIContentUnavailableConfiguration.loading()
            config.text = "Загрузка учебного плана…"
            return config

        case .failed(let message):
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "exclamationmark.triangle")
            config.text = "Учебный план не загрузился"
            config.secondaryText = message
            var button = UIButton.Configuration.borderedProminent()
            button.title = "Повторить"
            config.button = button
            config.buttonProperties.primaryAction = UIAction { [weak self] _ in
                Task { await self?.viewModel.load(trigger: .initial) }
            }
            return config

        case .empty:
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "graduationcap")
            config.text = "Учебный план недоступен"
            config.secondaryText = "Данные пока не выгружены из личного кабинета."
            return config
        }
    }

    @objc
    private func handleRefresh() {
        guard refreshTask == nil else { return }

        refreshTask = Task { [weak self] in
            guard let self else { return }
            let startedAt = Date()
            await viewModel.load(trigger: .pullToRefresh)
            let elapsed = Date().timeIntervalSince(startedAt)
            if elapsed < Layout.minimumRefreshDuration {
                try? await Task.sleep(for: .seconds(Layout.minimumRefreshDuration - elapsed))
            }
            refreshTask = nil
            applyPendingStateUpdate()
            if refreshControl.isRefreshing {
                refreshControl.endRefreshing()
            }
        }
    }
}

extension StudyPlanViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let sectionID = dataSource.sectionIdentifier(for: section),
              headerContent(for: sectionID) != nil,
              let header = tableView.dequeueReusableHeaderFooterView(withIdentifier: ReuseID.header) else {
            return nil
        }
        configureHeader(header, for: sectionID)
        return header
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard let sectionID = dataSource.sectionIdentifier(for: section),
              footerText(for: sectionID) != nil,
              let footer = tableView.dequeueReusableHeaderFooterView(withIdentifier: ReuseID.footer) else {
            return nil
        }
        configureFooter(footer, for: sectionID)
        return footer
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        dataSource.sectionIdentifier(for: section) == .picker
            ? Layout.pickerSectionHeaderHeight
            : UITableView.automaticDimension
    }
}

extension StudyPlanViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        if text != viewModel.searchText {
            viewModel.searchText = text
        }
    }
}

private final class StudyPlanCoursePickerCell: UITableViewCell {
    var onSelect: ((StudyPlanCourseFilter) -> Void)?

    private let control = UISegmentedControl()
    private var filters: [StudyPlanCourseFilter] = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()

        control.translatesAutoresizingMaskIntoConstraints = false
        control.addAction(UIAction { [weak self] _ in self?.selectionChanged() }, for: .valueChanged)
        contentView.addSubview(control)
        NSLayoutConstraint.activate([
            control.topAnchor.constraint(equalTo: contentView.topAnchor),
            control.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            control.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            control.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(courses: [Int], selection: StudyPlanCourseFilter) {
        let filters = [StudyPlanCourseFilter.all] + courses.map(StudyPlanCourseFilter.course)
        if filters != self.filters {
            self.filters = filters
            control.removeAllSegments()
            for (index, filter) in filters.enumerated() {
                control.insertSegment(withTitle: Self.title(for: filter), at: index, animated: false)
            }
        }
        let index = filters.firstIndex(of: selection) ?? 0
        if control.selectedSegmentIndex != index {
            control.selectedSegmentIndex = index
        }
    }

    private func selectionChanged() {
        guard filters.indices.contains(control.selectedSegmentIndex) else { return }
        HapticManager.shared.selection()
        onSelect?(filters[control.selectedSegmentIndex])
    }

    private static func title(for filter: StudyPlanCourseFilter) -> String {
        switch filter {
        case .all: return "Все"
        case .course(let course): return "\(course) курс"
        }
    }
}
