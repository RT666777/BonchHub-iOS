import SwiftUI
import UIKit

struct MenuSystemSearchBar: UIViewControllerRepresentable {
    let onActivate: (CGRect?) -> Void

    func makeUIViewController(context: Context) -> MenuSystemSearchBarController {
        MenuSystemSearchBarController()
    }

    func updateUIViewController(_ controller: MenuSystemSearchBarController, context: Context) {
        controller.onActivate = onActivate
    }

    static func dismantleUIViewController(_ controller: MenuSystemSearchBarController, coordinator: ()) {
        controller.remove()
    }
}

final class MenuSystemSearchBarController: UIViewController, UISearchBarDelegate {
    var onActivate: (CGRect?) -> Void = { _ in }

    private lazy var searchController: UISearchController = {
        let controller = UISearchController(searchResultsController: nil)
        controller.hidesNavigationBarDuringPresentation = false
        controller.searchBar.placeholder = "Поиск"
        controller.searchBar.delegate = self
        return controller
    }()

    private weak var itemHost: UINavigationItem?
    private var isRemoved = false

    private var hostItem: UINavigationItem? {
        var controller: UIViewController? = self
        while let current = controller {
            if current.parent is UINavigationController {
                return current.navigationItem
            }
            controller = current.parent
        }
        return nil
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        guard parent != nil else { return }
        install()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        install()
    }

    private func install() {
        guard !isRemoved, let hostItem else { return }
        itemHost = hostItem
        guard hostItem.searchController !== searchController else { return }
        hostItem.searchController = searchController
        hostItem.hidesSearchBarWhenScrolling = true
    }

    func remove() {
        isRemoved = true
        if itemHost?.searchController === searchController {
            itemHost?.searchController = nil
        }
    }

    func searchBarShouldBeginEditing(_ searchBar: UISearchBar) -> Bool {
        let field = searchBar.searchTextField
        let frame = field.window == nil ? nil : field.convert(field.bounds, to: nil)
        onActivate(frame)
        return false
    }
}
