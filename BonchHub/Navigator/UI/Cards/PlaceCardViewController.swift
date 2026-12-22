import SwiftUI
import UIKit

private nonisolated enum PlaceSection: Hashable, Sendable {
    case facts
    case nearby
    case photos
    case about
    case hours
    case contacts
    case people
    case attribution
}

private nonisolated enum PlaceItem: Hashable, Sendable {
    case facts
    case nearby
    case photos
    case statusNote
    case description
    case aliases
    case hours(Int)
    case contact(PlaceContactKind)
    case person(Int)
}

private nonisolated enum PlaceContactKind: Hashable, Sendable {
    case phone
    case email
    case website
    case telegram
}

final class PlaceCardViewController: NavigatorCardViewController {
    private let viewModel: NavigatorViewModel
    private let place: MapPlace
    private lazy var nearby: [NearbyPlace] = viewModel.nearby(place)

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var favoriteButton: UIButton?
    private var moreButton: UIButton?

    private lazy var dataSource = makeDataSource()
    private var sections: [PlaceSection] = []

    private lazy var photosController: UIHostingController<RoomPhotosView>? = {
        guard let roomName = roomNameForPhotos else { return nil }
        let controller = UIHostingController(rootView: RoomPhotosView(roomName: roomName, style: .embedded))
        controller.view.backgroundColor = .clear
        controller.sizingOptions = [.intrinsicContentSize]
        return controller
    }()

    init(viewModel: NavigatorViewModel, place: MapPlace) {
        self.viewModel = viewModel
        self.place = place
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setUpHeader()
        collectionView.selfSizingInvalidation = .enabledIncludingConstraints
        if let photosController {
            addChild(photosController)
            photosController.didMove(toParent: self)
        }
        collectionView.delegate = self
        applySnapshot()
    }

    override func apply(state: NavigatorState) {
        updateFavoriteButton()
    }

    private func setUpHeader() {
        titleLabel.text = MapPlaceFormatter.title(for: place)
        subtitleLabel.text = MapPlaceFormatter.subtitle(for: place)

        headerStack.addArrangedSubview(
            makeTitleRow(title: titleLabel, subtitle: subtitleLabel) { [weak self] in
                self?.viewModel.closeTopCard()
            }
        )

        let id = place.id
        let route = NavigatorActionButton.primary(title: "Маршрут", symbol: "arrow.triangle.turn.up.right.diamond.fill") { [weak self] in
            self?.viewModel.routeTo(id)
        }
        route.accessibilityHint = "Строит маршрут сюда"

        let favorite = NavigatorActionButton.icon(symbol: "star", accessibilityLabel: "Добавить в избранное") { [weak self] in
            self?.viewModel.toggleFavorite(id)
        }
        favoriteButton = favorite

        let more = NavigatorActionButton.icon(symbol: "ellipsis", accessibilityLabel: "Ещё")
        more.menu = UIMenu(children: [
            UIAction(title: "Маршрут отсюда", image: UIImage(systemName: "figure.walk")) { [weak self] _ in
                self?.viewModel.routeFrom(id)
            },
            UIAction(title: "Поделиться", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
                self?.share()
            }
        ])
        more.showsMenuAsPrimaryAction = true
        moreButton = more

        let actions = UIStackView(arrangedSubviews: [route, favorite, more])
        actions.axis = .horizontal
        actions.alignment = .fill
        actions.spacing = 10
        peekStack.addArrangedSubview(actions)
        updateFavoriteButton()
    }

    private func updateFavoriteButton() {
        guard let favoriteButton else { return }
        let isFavorite = viewModel.isFavorite(place.id)
        favoriteButton.configuration?.image = UIImage(systemName: isFavorite ? "star.fill" : "star")
        favoriteButton.accessibilityLabel = isFavorite ? "Убрать из избранного" : "Добавить в избранное"
        favoriteButton.accessibilityTraits = isFavorite ? [.button, .selected] : .button
    }

    private func share() {
        let text = [MapPlaceFormatter.title(for: place), MapPlaceFormatter.location(for: place), viewModel.service.map.title]
            .joined(separator: ", ")
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = moreButton
        present(controller, animated: true)
    }

    private var roomNameForPhotos: String? {
        guard place.roomNumber != nil, let number = MapPlaceFormatter.roomNumberText(for: place) else { return nil }
        switch viewModel.campus {
        case .bolshevikov: return number
        case .moika: return "\(number) · Мойка 61"
        }
    }

    private var hoursLines: [(title: String, value: String)] {
        let hours = place.info.hours
        var lines: [(String, String)] = []
        let opening = hours.opening.map(\.timeRange).joined(separator: ", ")
        if !opening.isEmpty { lines.append((hours.weekdaysTitle ?? "Приём", opening)) }
        for interval in hours.reception { lines.append(("Приём студентов", interval.timeRange)) }
        for interval in hours.breaks { lines.append(("Перерыв", interval.timeRange)) }
        return lines
    }

    private var contactKinds: [PlaceContactKind] {
        let contacts = place.info.contacts
        var kinds: [PlaceContactKind] = []
        if contacts.phone != nil { kinds.append(.phone) }
        if contacts.email != nil { kinds.append(.email) }
        if contacts.telegram != nil { kinds.append(.telegram) }
        if contacts.website != nil { kinds.append(.website) }
        return kinds
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<PlaceSection, PlaceItem>()
        snapshot.appendSections([.facts])
        snapshot.appendItems([.facts], toSection: .facts)

        if !nearby.isEmpty {
            snapshot.appendSections([.nearby])
            snapshot.appendItems([.nearby], toSection: .nearby)
        }
        if roomNameForPhotos != nil {
            snapshot.appendSections([.photos])
            snapshot.appendItems([.photos], toSection: .photos)
        }
        var about: [PlaceItem] = []
        if place.amenity?.statusNote != nil { about.append(.statusNote) }
        if place.info.description != nil { about.append(.description) }
        if !aliasesText.isEmpty { about.append(.aliases) }
        if !about.isEmpty {
            snapshot.appendSections([.about])
            snapshot.appendItems(about, toSection: .about)
        }
        if !hoursLines.isEmpty {
            snapshot.appendSections([.hours])
            snapshot.appendItems(hoursLines.indices.map(PlaceItem.hours), toSection: .hours)
        }
        if !contactKinds.isEmpty {
            snapshot.appendSections([.contacts])
            snapshot.appendItems(contactKinds.map(PlaceItem.contact), toSection: .contacts)
        }
        if !place.info.people.isEmpty {
            snapshot.appendSections([.people])
            snapshot.appendItems(place.info.people.indices.map(PlaceItem.person), toSection: .people)
        }

        sections = snapshot.sectionIdentifiers
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private var aliasesText: String {
        let title = MapPlaceFormatter.title(for: place).lowercased()
        let description = (place.info.description ?? "").lowercased()
        return place.info.aliases
            .filter { $0.lowercased() != title && !description.contains($0.lowercased()) }
            .joined(separator: ", ")
    }

    override func layoutSection(at index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        guard sections.indices.contains(index) else { return nil }
        switch sections[index] {
        case .nearby:
            return listSection(hasHeader: true, showsSeparators: false, environment: environment)
        case .photos:
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(140))
            let section = NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)]))
            section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)
            return section
        case .attribution, .facts:
            return listSection(showsSeparators: false, environment: environment)
        case .hours, .contacts, .people:
            return listSection(hasHeader: true, environment: environment)
        case .about:
            return listSection(environment: environment)
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<PlaceSection, PlaceItem> {
        let facts = UICollectionView.CellRegistration<PlaceFactsCell, MapPlace> { cell, _, place in
            cell.configure(with: place)
        }
        let nearbyStrip = UICollectionView.CellRegistration<NearbyStripCell, PlaceItem> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.configure(with: self.nearby) { [weak self] id in
                self?.viewModel.selectPlace(id)
            }
        }
        let photos = UICollectionView.CellRegistration<HostedViewCell, String> { [weak self] cell, _, _ in
            guard let self, let controller = self.photosController else { return }
            cell.host(controller.view)
            cell.backgroundConfiguration = .clear()
        }
        let list = UICollectionView.CellRegistration<NavigatorListCell, PlaceItem> { [weak self] cell, _, item in
            self?.configure(cell, with: item)
        }
        let header = UICollectionView.SupplementaryRegistration<NavigatorListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            guard let self, self.sections.indices.contains(indexPath.section) else { return }
            let text: String
            switch self.sections[indexPath.section] {
            case .nearby: text = "Рядом"
            case .hours: text = "Часы работы"
            case .contacts: text = "Контакты"
            case .people: text = "Кто здесь"
            default: text = ""
            }
            header.contentConfiguration = NavigatorListStyle.header(text)
        }

        let dataSource = UICollectionViewDiffableDataSource<PlaceSection, PlaceItem>(
            collectionView: collectionView
        ) { [weak self] collectionView, indexPath, item in
            guard let self else {
                return collectionView.dequeueConfiguredReusableCell(using: list, for: indexPath, item: item)
            }
            switch item {
            case .facts:
                return collectionView.dequeueConfiguredReusableCell(using: facts, for: indexPath, item: self.place)
            case .nearby:
                return collectionView.dequeueConfiguredReusableCell(using: nearbyStrip, for: indexPath, item: item)
            case .photos:
                return collectionView.dequeueConfiguredReusableCell(using: photos, for: indexPath, item: self.roomNameForPhotos ?? "")
            default:
                return collectionView.dequeueConfiguredReusableCell(using: list, for: indexPath, item: item)
            }
        }
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            if let peek = self?.peekView(ofKind: kind, at: indexPath) { return peek }
            return collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func configure(_ cell: UICollectionViewListCell, with item: PlaceItem) {
        cell.accessories = []
        var content = UIListContentConfiguration.valueCell()

        switch item {
        case .statusNote:
            content = .cell()
            content.text = place.amenity?.statusNote
            content.textProperties.numberOfLines = 0
            content.textProperties.lineBreakMode = .byWordWrapping
            content.textProperties.color = .secondaryLabel
            content.image = PlaceStyle.symbol("exclamationmark.triangle.fill")
            content.imageProperties.tintColor = .systemOrange

        case .description:
            content = .cell()
            content.text = place.info.description
            content.textProperties.numberOfLines = 0
            content.textProperties.lineBreakMode = .byWordWrapping

        case .aliases:
            content = .subtitleCell()
            content.text = "Также"
            content.textProperties.color = NavigatorListStyle.secondaryColor
            content.textProperties.font = .preferredFont(forTextStyle: .footnote)
            content.secondaryText = aliasesText
            content.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
            content.secondaryTextProperties.color = .label
            content.secondaryTextProperties.numberOfLines = 0
            content.secondaryTextProperties.lineBreakMode = .byWordWrapping

        case .hours(let index):
            let line = hoursLines[index]
            content.text = line.title
            content.secondaryText = line.value
            content.prefersSideBySideTextAndSecondaryText = true

        case .contact(let kind):
            content = .subtitleCell()
            let contacts = place.info.contacts
            let symbol: String
            switch kind {
            case .phone:
                content.text = contacts.phone
                content.secondaryText = "Телефон"
                symbol = "phone.fill"
            case .email:
                content.text = contacts.email
                content.secondaryText = "Почта"
                symbol = "envelope.fill"
            case .telegram:
                content.text = contacts.telegram
                content.secondaryText = "Телеграм"
                symbol = "paperplane.fill"
            case .website:
                content.text = contacts.website?.host() ?? contacts.website?.absoluteString
                content.secondaryText = "Страница на сайте СПбГУТ"
                symbol = "safari.fill"
            }
            content.textProperties.color = .tintColor
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            content.setSymbol(symbol, tint: NavigatorListStyle.accentColor)

        case .person(let index):
            let person = place.info.people[index]
            content = .subtitleCell()
            content.text = person.name
            content.secondaryText = [person.position, person.hours.map { "Приём: \($0)" }]
                .compactMap { $0 }
                .joined(separator: "\n")
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            content.secondaryTextProperties.numberOfLines = 0
            content.setSymbol("person.fill", tint: NavigatorListStyle.secondaryColor)
            if !person.phones.isEmpty || person.email != nil || person.page != nil {
                cell.accessories = [.disclosureIndicator()]
            }

        case .facts, .nearby, .photos:
            break
        }
        cell.contentConfiguration = content
    }
}

extension PlaceCardViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .contact: return true
        case .person(let index): return !place.info.people[index].isUnreachable
        default: return false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .contact(let kind):
            open(contact: kind)
        case .person(let index):
            presentActions(for: place.info.people[index], from: collectionView.cellForItem(at: indexPath))
        default:
            break
        }
    }

    private func open(contact kind: PlaceContactKind) {
        let contacts = place.info.contacts
        let url: URL?
        switch kind {
        case .phone: url = contacts.phone.flatMap(PhoneDialing.url(for:))
        case .email: url = contacts.email.flatMap { URL(string: "mailto:\($0)") }
        case .website: url = contacts.website
        case .telegram:
            url = contacts.telegram.flatMap { handle in
                URL(string: handle.hasPrefix("http") ? handle : "https://t.me/\(handle.trimmingCharacters(in: CharacterSet(charactersIn: "@")))")
            }
        }
        if let url { UIApplication.shared.open(url) }
    }

    private func presentActions(for person: PlacePerson, from cell: UIView?) {
        let sheet = UIAlertController(title: person.name, message: person.position, preferredStyle: .actionSheet)
        for phone in person.phones {
            guard let url = PhoneDialing.url(for: phone) else { continue }
            sheet.addAction(UIAlertAction(title: "Позвонить: \(phone)", style: .default) { _ in
                UIApplication.shared.open(url)
            })
        }
        if let email = person.email, let url = URL(string: "mailto:\(email)") {
            sheet.addAction(UIAlertAction(title: "Написать: \(email)", style: .default) { _ in
                UIApplication.shared.open(url)
            })
        }
        if let page = person.page {
            sheet.addAction(UIAlertAction(title: "Страница на сайте", style: .default) { _ in
                UIApplication.shared.open(page)
            })
        }
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        sheet.popoverPresentationController?.sourceView = cell
        sheet.popoverPresentationController?.sourceRect = cell?.bounds ?? .zero
        present(sheet, animated: true)
    }
}

private extension PlacePerson {
    var isUnreachable: Bool { phones.isEmpty && email == nil && page == nil }
}

nonisolated enum PhoneDialing {
    static func url(for text: String) -> URL? {
        let parts = text.lowercased().components(separatedBy: "доб")
        let main = parts[0].filter { $0.isNumber || $0 == "+" }
        guard main.filter(\.isNumber).count >= 7 else { return nil }
        let extensionDigits = parts.count > 1 ? parts[1].filter(\.isNumber) : ""
        return URL(string: "tel:\(main)\(extensionDigits.isEmpty ? "" : ",\(extensionDigits)")")
    }
}

private final class HostedViewCell: UICollectionViewCell {
    private weak var hostedView: UIView?

    func host(_ view: UIView) {
        guard hostedView !== view else { return }
        hostedView?.removeFromSuperview()
        hostedView = view
        view.translatesAutoresizingMaskIntoConstraints = false
        contentView.clipsToBounds = true
        contentView.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: contentView.topAnchor),
            view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }
}

private final class PlaceFactsCell: UICollectionViewListCell {
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fill
        stack.alignment = .top
        stack.spacing = 28
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        backgroundConfiguration = NavigatorListStyle.cellBackground
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with place: MapPlace) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        var facts: [(title: String, value: String, color: UIColor)] = []
        if let number = MapPlaceFormatter.roomNumberText(for: place) {
            facts.append(("Аудитория", number, .label))
        }
        facts.append(("Этаж", "\(place.floor.rawValue)", .label))
        if let wing = place.wing, place.roomNumber == nil { facts.append(("Корпус", "\(wing)", .label)) }

        if let status = place.amenity?.status, let title = status.title {
            facts.append(("Состояние", title, status == .outOfOrder ? .systemRed : .systemOrange))
        }

        if let status = place.info.hours.status(at: Date(), calendar: .currentRu) {
            switch status {
            case .open(let until):
                facts.append(("Открыто", "до \(PlaceHours.Interval.format(until))", .systemGreen))
            case .onBreak(let until):
                facts.append(("Перерыв", "до \(PlaceHours.Interval.format(until))", .systemOrange))
            case .closed(let opensAt):
                facts.append(("Закрыто", opensAt.map { "откроется в \(PlaceHours.Interval.format($0))" } ?? "сегодня", .systemRed))
            }
        }

        for fact in facts {
            let title = UILabel()
            title.text = fact.title
            title.font = .preferredFont(forTextStyle: .footnote)
            title.textColor = NavigatorListStyle.secondaryColor
            title.adjustsFontForContentSizeCategory = true

            let value = UILabel()
            value.text = fact.value
            value.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
            value.textColor = fact.color
            value.adjustsFontForContentSizeCategory = true
            value.numberOfLines = 2

            let column = UIStackView(arrangedSubviews: [title, value])
            column.axis = .vertical
            column.alignment = .leading
            column.spacing = 1
            column.isAccessibilityElement = true
            column.accessibilityLabel = "\(fact.title): \(fact.value)"
            column.setContentHuggingPriority(.required, for: .horizontal)
            stack.addArrangedSubview(column)
        }
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(spacer)
    }
}

private final class NearbyStripCell: NavigatorListCell {
    private let strip = NavigatorChipStripView(outset: 0, inset: NavigatorCardViewController.contentMargin)
    private var shownIDs: [MapNodeID] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        strip.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(strip)
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            strip.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            strip.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with nearby: [NearbyPlace], onSelect: @escaping (MapNodeID) -> Void) {
        let ids = nearby.map(\.place.id)
        guard ids != shownIDs else { return }
        shownIDs = ids
        strip.setChips(nearby.map { item in
            let what = item.place.group == .transit ? "Лифт" : item.place.group.title
            let distance = item.isOnSameFloor ? "\(item.meters) м" : item.place.floor.title
            let spoken = item.isOnSameFloor ? "\(item.meters) метров" : item.place.floor.title
            let id = item.place.id
            return NavigatorChipView(
                content: .init(
                    title: what,
                    detail: distance,
                    symbol: PlaceStyle.symbolName(for: item.place),
                    symbolTint: PlaceStyle.tint(for: item.place),
                    accessibilityLabel: "\(what), \(spoken)"
                )
            ) { onSelect(id) }
        })
    }
}
