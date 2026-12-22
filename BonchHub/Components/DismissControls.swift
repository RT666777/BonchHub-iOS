import SwiftUI
import UIKit

enum DismissKind {
    case close
    case cancel

    var title: String {
        switch self {
        case .close: "Закрыть"
        case .cancel: "Отмена"
        }
    }
}

struct DismissToolbarItem: ToolbarContent {
    private let kind: DismissKind
    private let isDisabled: Bool
    private let besidePrimaryAction: Bool
    private let action: () -> Void

    init(
        _ kind: DismissKind,
        isDisabled: Bool = false,
        besidePrimaryAction: Bool = false,
        action: @escaping () -> Void
    ) {
        self.kind = kind
        self.isDisabled = isDisabled
        self.besidePrimaryAction = besidePrimaryAction
        self.action = action
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: besidePrimaryAction ? .cancellationAction : .topBarTrailing) {
            if #available(iOS 26.0, *) {
                Button(role: kind == .close ? .close : .cancel, action: action)
                    .accessibilityLabel(kind.title)
                    .disabled(isDisabled)
            } else {
                Button(kind.title, action: action)
                    .disabled(isDisabled)
            }
        }
    }
}

struct DoneToolbarItem: ToolbarContent {
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            if #available(iOS 26.0, *) {
                Button(role: .confirm, action: action)
                    .accessibilityLabel("Готово")
            } else {
                Button("Готово", action: action)
                    .fontWeight(.semibold)
            }
        }
    }
}

struct SaveToolbarItem: ToolbarContent {
    private let title: String
    private let isDisabled: Bool
    private let isInProgress: Bool
    private let action: () -> Void

    init(
        title: String = "Сохранить",
        isDisabled: Bool = false,
        isInProgress: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isDisabled = isDisabled
        self.isInProgress = isInProgress
        self.action = action
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            if isInProgress {
                ProgressView()
            } else if #available(iOS 26.0, *) {
                Button(role: .confirm, action: action)
                    .accessibilityLabel(title)
                    .disabled(isDisabled)
            } else {
                Button(title, action: action)
                    .fontWeight(.semibold)
                    .disabled(isDisabled)
            }
        }
    }
}

extension UIBarButtonItem {
    static func dismissItem(_ kind: DismissKind, handler: @escaping () -> Void) -> UIBarButtonItem {
        let action = UIAction { _ in handler() }
        let item: UIBarButtonItem
        if #available(iOS 26.0, *) {
            item = UIBarButtonItem(systemItem: kind == .close ? .close : .cancel, primaryAction: action)
        } else {
            item = UIBarButtonItem(title: kind.title, primaryAction: action)
        }
        item.accessibilityLabel = kind.title
        return item
    }
}
