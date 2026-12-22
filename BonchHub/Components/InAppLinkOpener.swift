import SafariServices
import UIKit

@MainActor
enum InAppLinkOpener {
    static func open(_ url: URL, from presenter: UIViewController) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            UIApplication.shared.open(url)
            return
        }

        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { [weak presenter] openedInApp in
            guard !openedInApp, let presenter else { return }
            let safari = SFSafariViewController(url: url)
            safari.dismissButtonStyle = .close
            presenter.present(safari, animated: true)
        }
    }
}
