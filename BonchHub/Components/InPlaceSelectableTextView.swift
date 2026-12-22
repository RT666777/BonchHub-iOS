import UIKit

class InPlaceSelectableTextView: UITextView, UIEditMenuInteractionDelegate {
    private(set) var isInPlaceSelectionActive = false
    var onInPlaceSelectionEnd: (() -> Void)?

    private lazy var selectionMenu = UIEditMenuInteraction(delegate: self)

    func beginInPlaceSelection() {
        guard !isInPlaceSelectionActive, attributedText.length > 0 else { return }
        isInPlaceSelectionActive = true
        if selectionMenu.view == nil {
            addInteraction(selectionMenu)
        }
        guard becomeFirstResponder() else {
            endInPlaceSelection()
            return
        }
        selectedRange = NSRange(location: 0, length: attributedText.length)

        layoutIfNeeded()
        guard let range = selectedTextRange else { return }
        let firstLine = firstRect(for: range)
        selectionMenu.presentEditMenu(with: UIEditMenuConfiguration(
            identifier: nil,
            sourcePoint: CGPoint(x: firstLine.midX, y: firstLine.minY)
        ))
    }

    func endInPlaceSelection() {
        guard isInPlaceSelectionActive else { return }
        isInPlaceSelectionActive = false
        selectionMenu.dismissMenu()
        selectedRange = NSRange(location: 0, length: 0)
        if isFirstResponder {
            _ = super.resignFirstResponder()
        }
        onInPlaceSelectionEnd?()
    }

    func inPlaceSelectionDidChange() {
        guard isInPlaceSelectionActive, selectedRange.length == 0 else { return }
        endInPlaceSelection()
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            endInPlaceSelection()
        }
        return resigned
    }
}

extension UIView {
    func activeInPlaceSelection(containing touch: UITouch) -> InPlaceSelectableTextView? {
        var view = touch.view
        while let current = view, current !== self {
            if let text = current as? InPlaceSelectableTextView, text.isInPlaceSelectionActive {
                return text
            }
            view = current.superview
        }
        return nil
    }
}
