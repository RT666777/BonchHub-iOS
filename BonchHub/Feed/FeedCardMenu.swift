import SwiftUI
import UIKit

@MainActor
final class FeedCardMenuTrigger {
    fileprivate var present: (() -> Void)?

    func callAsFunction() {
        present?()
    }
}

struct FeedCardMenuContent {
    struct Reactions {
        let chosen: String?
        let toggle: (String) -> Void
        let bar: ReactionsBarHandle
    }

    let reactions: Reactions?
    let actions: [ChatContextMenuAction]
}

extension View {
    func feedCardMenu(
        trigger: FeedCardMenuTrigger,
        accessibilityName: String = "Реакции и действия",
        background: UIColor = .systemBackground,
        liftMargin: CGFloat = 0,
        content: @escaping () -> FeedCardMenuContent
    ) -> some View {
        modifier(FeedCardMenuModifier(
            trigger: trigger,
            accessibilityName: accessibilityName,
            background: background,
            liftMargin: liftMargin,
            makeContent: content
        ))
    }
}

private struct FeedCardMenuModifier: ViewModifier {
    let trigger: FeedCardMenuTrigger
    let accessibilityName: String
    let background: UIColor
    let liftMargin: CGFloat
    let makeContent: () -> FeedCardMenuContent

    @State private var cardAnchor = CardMenuAnchorHandle()
    @State private var press = CardMenuPress(timing: .deliberate)
    @State private var openMenu = OpenMenu()
    @State private var isLiftedIntoMenu = false
    @State private var isPressed = false
    @State private var pressedScale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cornerRadius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background(Color(background))
            .background(CardMenuAnchor(handle: cardAnchor))
            .opacity(opacity)
            .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
            .background(CardMenuWindowLongPress(
                onTouchChanged: handleTouch,
                onBegan: presentMenu,
                onMoved: { [openMenu] point in openMenu.menu?.trackPress(at: point) },
                onEnded: { [openMenu] point in
                    if let point {
                        openMenu.menu?.endPress(at: point)
                    } else {
                        openMenu.menu?.cancelPress()
                    }
                },
                minimumPressDuration: press.timing.minimumPressDuration
            ))
            .accessibilityAction(named: accessibilityName) { presentMenu() }
            .onAppear { trigger.present = presentMenu }
    }

    private var opacity: Double {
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
            cardAnchor.view?.makeCapture(cornerRadius: Self.cornerRadius, margin: liftMargin, background: background)
        }, start: { capture in
            pressedScale = CardMenuPress.pressedScale(for: capture.frameInWindow.size)
            withAnimation(press.timing.pressAnimation) {
                isPressed = true
            }
        })
    }

    private func presentMenu() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let scale = isPressed && !reduceMotion ? pressedScale : 1
        guard let anchor = cardAnchor.view,
              let window = anchor.window,
              let capture = press.takeCapture() ?? anchor.makeCapture(cornerRadius: Self.cornerRadius, margin: liftMargin, background: background) else {
            return
        }

        let content = makeContent()
        let reactions = content.reactions.map { reactions in
            ChatContextMenuReactions(
                quick: ChatReactionCatalog.quick,
                extra: ChatReactionCatalog.extra,
                chosen: reactions.chosen.map(ChatReactionCatalog.display(for:)),
                onSelect: { emoji, flight in
                    reactions.toggle(emoji)
                    guard let flight else { return }
                    if let bar = reactions.bar.view {
                        bar.land(flight, key: ChatReactionCatalog.canonical(emoji))
                    } else {
                        flight.dissolve()
                    }
                }
            )
        }

        openMenu.menu = ChatMessageContextMenu.present(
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
                currentFrameInWindow: { [weak anchor, liftMargin] in
                    guard let anchor, let window = anchor.window else { return nil }
                    return anchor.convert(anchor.bounds, to: window).insetBy(dx: -liftMargin, dy: 0)
                }
            ),
            reactions: reactions,
            actions: content.actions
        )
    }
}

@MainActor
private final class OpenMenu {
    weak var menu: ChatMessageContextMenu?
}
