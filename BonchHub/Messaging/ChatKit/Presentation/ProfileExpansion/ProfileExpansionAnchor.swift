import SwiftUI
import UIKit

enum ProfileExpansionAnchor {
    case photo
    case name
    case role
    case presence
}

final class ProfileExpansionAnchorView: UIView {
    var anchor: ProfileExpansionAnchor = .photo
}

private struct ProfileExpansionAnchorMarker: UIViewRepresentable {
    let anchor: ProfileExpansionAnchor

    func makeUIView(context: Context) -> ProfileExpansionAnchorView {
        let view = ProfileExpansionAnchorView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.anchor = anchor
        return view
    }

    func updateUIView(_ uiView: ProfileExpansionAnchorView, context: Context) {
        uiView.anchor = anchor
    }
}

extension View {
    func profileExpansionAnchor(_ anchor: ProfileExpansionAnchor) -> some View {
        background(ProfileExpansionAnchorMarker(anchor: anchor))
    }
}
