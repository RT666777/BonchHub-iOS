import SwiftUI

nonisolated enum StatusDetail: Identifiable, Hashable {
    case emoji(urlString: String, roleName: String?)
    case badge(UserBadge)

    var id: String {
        switch self {
        case .emoji(let urlString, let roleName):
            return "emoji:\(urlString)|\(roleName ?? "")"
        case .badge(let badge):
            return "badge:\(badge.id)"
        }
    }
}

struct StatusDetailPresenter {
    let present: (StatusDetail) -> Void
}

private struct StatusDetailPresenterKey: EnvironmentKey {
    static let defaultValue: StatusDetailPresenter? = nil
}

extension EnvironmentValues {
    var statusDetailPresenter: StatusDetailPresenter? {
        get { self[StatusDetailPresenterKey.self] }
        set { self[StatusDetailPresenterKey.self] = newValue }
    }
}

extension View {
    func statusDetailPresentation() -> some View {
        modifier(StatusDetailPresentationModifier())
    }
}

private struct StatusDetailPresentationModifier: ViewModifier {
    @State private var detail: StatusDetail?

    func body(content: Content) -> some View {
        content
            .environment(\.statusDetailPresenter, StatusDetailPresenter { detail = $0 })
            .sheet(item: $detail) { detail in
                StatusEmojiBottomSheet(detail: detail)
            }
    }
}
