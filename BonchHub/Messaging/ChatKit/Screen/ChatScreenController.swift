import UIKit

private final class ChatScreenProxy: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var onScroll: (() -> Void)?
    var onBackgroundTap: (() -> Void)?
    var shouldReceiveBackgroundTap: ((UITouch) -> Bool)?

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?()
    }

    @objc
    func handleBackgroundTap() {
        onBackgroundTap?()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        shouldReceiveBackgroundTap?(touch) ?? true
    }
}

private enum ChatScreenLayout {
    static let historyPrefetchDistance: CGFloat = 80.0
    static let ownSendBottomWindow: CFTimeInterval = 1.5

    static let topEdgeTransitionLength: CGFloat = 80.0
    static let topEdgeOverhang: CGFloat = 34.0
    static let bottomEdgeTransitionLength: CGFloat = 60.0
    static let bottomEdgeLiftAbovePanel: CGFloat = 8.0
    static let bottomEdgeReachBelowPanel: CGFloat = 200.0
    static let edgeMaxBlurRadius: CGFloat = 1.0
}

enum ChatScreenPresentation {
    case interactive
    case preview
}

class ChatScreenController<Item: TimelineRowItem>: UIViewController, TimelineListSource {
    let presentation: ChatScreenPresentation

    init(presentation: ChatScreenPresentation = .interactive) {
        self.presentation = presentation
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    let listContainerView = UIView()
    let listView = TimelineListView<Item>()
    let composerContainer = UIStackView()
    let composerView = TelegramTextInputComposerView()
    var composerAccessoryPanel: ChatComposerAccessoryPanelView { composerView.accessoryPanel }
    var isComposerAccessoryShown: Bool { composerView.isAccessoryShown }

    private let topEdgeEffectView = ChatEdgeEffectView(
        edge: .top,
        transitionLength: ChatScreenLayout.topEdgeTransitionLength,
        maxBlurRadius: ChatScreenLayout.edgeMaxBlurRadius
    )
    private let bottomEdgeEffectView = ChatEdgeEffectView(
        edge: .bottom,
        transitionLength: ChatScreenLayout.bottomEdgeTransitionLength,
        maxBlurRadius: ChatScreenLayout.edgeMaxBlurRadius
    )
    private let sendFlightOverlay = UIView()
    private let dismissKeyboardTapGesture = UITapGestureRecognizer()
    private let proxy = ChatScreenProxy()

    private var composerLeadingConstraint: NSLayoutConstraint?
    private var composerTrailingConstraint: NSLayoutConstraint?
    private var composerBottomToKeyboardConstraint: NSLayoutConstraint?
    private var composerBottomToSafeAreaConstraint: NSLayoutConstraint?

    private(set) var keyboard: ChatKeyboardChoreographer?

    private lazy var sendFlight = ComposerSendFlight(overlay: sendFlightOverlay) { [weak self] rowID in
        guard let self else { return nil }
        return self.listView.rowFrame(forID: rowID, in: self.view)
    }

    private var ownSendAt: CFTimeInterval?
    private var ownSendSourceFrame: CGRect?
    private var pendingSendFlightRowID: String?
    private(set) var preservedHistoryAnchor: TimelineVisibleAnchor?

    private struct PendingReveal {
        let matches: (Item) -> Bool
        var attempts: Int
    }

    private var pendingReveal: PendingReveal?
    private static var maximumRevealHistoryAttempts: Int { 8 }

    var topEdgeCoveredHeight: CGFloat = 0.0 {
        didSet {
            guard abs(topEdgeCoveredHeight - oldValue) > 0.5 else { return }
            view.setNeedsLayout()
        }
    }

    var timelineHeaderHeight: CGFloat { 0.0 }

    var canLoadMoreHistory: Bool { false }

    func loadMoreHistory() {}

    func handleSend(body: String) {}

    var sendCreatesNewRow: Bool { true }

    var hasComposerAttachment: Bool { false }

    func ownSendFlies(_ item: Item) -> Bool { true }

    func resolveAnchor(items: [Item]) -> TimelineAnchor { .auto }

    func timelineRowKind(for item: Item) -> String { "" }
    func timelineMakeRowView(kind: String) -> TimelineRowView { TimelineRowView(reuseKind: kind) }
    func timelineConfigureRowView(_ view: TimelineRowView, item: Item, width: CGFloat) {}
    func timelineRowHeight(for item: Item, width: CGFloat) -> CGFloat { 0.0 }

    func timelineAnimateRowAppearance(_ view: TimelineRowView, item: Item, remaining: CFTimeInterval) {
        guard item.timelineRowID != pendingSendFlightRowID else { return }
        animateOrdinaryRowAppearance(view, item: item, remaining: remaining)
    }

    func animateOrdinaryRowAppearance(_ view: TimelineRowView, item: Item, remaining: CFTimeInterval) {}

    deinit {}

    override func viewDidLoad() {
        super.viewDidLoad()

        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
                self.listView.reconfigureMountedRows()
            }
        }

        view.backgroundColor = ChatPalette.chatBackground
        WinterBackdropView.install(in: view, mood: .chat, base: ChatPalette.chatBackground)

        installTimeline()
        if presentation == .interactive {
            installComposer()
            installKeyboardChoreography()
        }

        sendFlightOverlay.isUserInteractionEnabled = false
        view.addSubview(sendFlightOverlay)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        dismissMessageContextMenu()
        endTextSelection()
        sendFlight.finish()
        UIView.performWithoutAnimation {
            view.endEditing(true)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutTopEdgeEffect()
        updateBottomInset()
        if sendFlightOverlay.frame != view.bounds {
            sendFlightOverlay.frame = view.bounds
        }
        if view.subviews.last !== sendFlightOverlay {
            view.bringSubviewToFront(sendFlightOverlay)
        }
    }

    private func layoutTopEdgeEffect() {
        let height = topEdgeCoveredHeight > 0.5
            ? topEdgeCoveredHeight + ChatScreenLayout.topEdgeOverhang
            : 0.0
        let frame = CGRect(x: 0.0, y: 0.0, width: listContainerView.bounds.width, height: height)
        if topEdgeEffectView.frame != frame {
            topEdgeEffectView.frame = frame
        }
        topEdgeEffectView.isHidden = height < 0.5
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        keyboard?.settleImmediately()
    }

    private func installTimeline() {
        listContainerView.backgroundColor = .clear
        listView.backgroundColor = .clear
        listView.showsVerticalScrollIndicator = false
        listView.alwaysBounceVertical = true
        listView.contentInsetAdjustmentBehavior = .always
        listView.rowSource = self
        listView.delegate = proxy

        proxy.onScroll = { [weak self] in self?.maybeLoadHistory() }
        proxy.onBackgroundTap = { [weak self] in self?.handleBackgroundTap() }
        proxy.shouldReceiveBackgroundTap = { [weak self] touch in
            guard let self else { return true }
            if self.listView.activeInPlaceSelection(containing: touch) != nil { return false }
            return touch.view?.isDescendant(of: self.composerContainer) != true
        }

        dismissKeyboardTapGesture.addTarget(proxy, action: #selector(ChatScreenProxy.handleBackgroundTap))
        dismissKeyboardTapGesture.cancelsTouchesInView = false
        dismissKeyboardTapGesture.delegate = proxy
        listView.addGestureRecognizer(dismissKeyboardTapGesture)

        view.addSubview(listContainerView)
        listContainerView.addSubview(listView)
        listContainerView.translatesAutoresizingMaskIntoConstraints = false
        listView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(topEdgeEffectView)

        if #available(iOS 26.0, *) {
            listView.topEdgeEffect.isHidden = true
            listView.bottomEdgeEffect.isHidden = true
        }

        NSLayoutConstraint.activate([
            listContainerView.topAnchor.constraint(equalTo: view.topAnchor),
            listContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            listContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            listContainerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            listView.topAnchor.constraint(equalTo: listContainerView.topAnchor),
            listView.leadingAnchor.constraint(equalTo: listContainerView.leadingAnchor),
            listView.trailingAnchor.constraint(equalTo: listContainerView.trailingAnchor),
            listView.bottomAnchor.constraint(equalTo: listContainerView.bottomAnchor)
        ])
    }

    private func installComposer() {
        composerContainer.axis = .vertical
        composerContainer.addArrangedSubview(composerView)

        composerView.onSend = { [weak self] in
            self?.beginOwnSend()
        }
        composerView.onHeightChanged = { [weak self] _ in
            self?.updateBottomInset()
        }

        view.addSubview(composerContainer)
        composerContainer.translatesAutoresizingMaskIntoConstraints = false

        composerContainer.insertSubview(bottomEdgeEffectView, at: 0)
        bottomEdgeEffectView.translatesAutoresizingMaskIntoConstraints = false
        composerLeadingConstraint = composerContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        composerTrailingConstraint = composerContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        composerBottomToKeyboardConstraint = composerContainer.bottomAnchor.constraint(
            equalTo: view.keyboardLayoutGuide.topAnchor,
            constant: -ChatKeyboardChoreographer.keyboardGap
        )
        composerBottomToSafeAreaConstraint = composerContainer.bottomAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.bottomAnchor,
            constant: -ChatKeyboardChoreographer.collapsedPanelBottomGap
        )

        NSLayoutConstraint.activate([
            bottomEdgeEffectView.topAnchor.constraint(
                equalTo: composerContainer.topAnchor,
                constant: -ChatScreenLayout.bottomEdgeLiftAbovePanel
            ),
            bottomEdgeEffectView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomEdgeEffectView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomEdgeEffectView.bottomAnchor.constraint(
                equalTo: composerContainer.bottomAnchor,
                constant: ChatScreenLayout.bottomEdgeReachBelowPanel
            ),
            composerLeadingConstraint!,
            composerTrailingConstraint!,
            composerBottomToSafeAreaConstraint!
        ])
    }

    private func installKeyboardChoreography() {
        let keyboard = ChatKeyboardChoreographer(
            hostView: view,
            panel: ChatKeyboardChoreographer.Panel(
                container: composerContainer,
                leading: composerLeadingConstraint!,
                trailing: composerTrailingConstraint!,
                bottomToKeyboard: composerBottomToKeyboardConstraint!,
                bottomToSafeArea: composerBottomToSafeAreaConstraint!
            ),
            timeline: listView,
            onPresenceChanged: { [weak self] presence in
                self?.composerView.setKeyboardPresence(presence)
            },
            onPanelEdgeMoved: { [weak self] transition in
                self?.updateBottomInset(transition)
            }
        )
        self.keyboard = keyboard
        composerView.textView.inputAccessoryView = keyboard.keyboardHandle
        composerView.textView.onWillChangeFocus = { [weak listView] in
            listView?.handDecayToRenderServer()
        }
        keyboard.start()
    }

    func showComposerAccessory(_ content: ChatComposerAccessoryContent, animated: Bool) {
        composerView.accessoryPanel.configure(content)
        guard !composerView.isAccessoryShown else { return }
        guard animated else {
            composerView.setAccessoryShown(true, animated: false)
            return
        }
        animateComposerLayoutChange {
            self.composerView.setAccessoryShown(true, animated: true)
        }
    }

    func hideComposerAccessory(animated: Bool) {
        guard composerView.isAccessoryShown else { return }
        guard animated else {
            composerView.setAccessoryShown(false, animated: false)
            return
        }
        animateComposerLayoutChange {
            self.composerView.setAccessoryShown(false, animated: true)
        }
    }

    private func animateComposerLayoutChange(_ changes: @escaping () -> Void) {
        keyboard?.panelWillMove()
        UIView.animate(
            withDuration: 0.4,
            delay: 0,
            usingSpringWithDamping: 1,
            initialSpringVelocity: 0,
            options: [.beginFromCurrentState, .allowUserInteraction, .overrideInheritedDuration, .overrideInheritedCurve]
        ) {
            changes()
            self.composerContainer.layoutIfNeeded()
            self.view.layoutIfNeeded()
        }
    }

    func replaceComposer(with replacement: UIView) {
        guard composerReplacement !== replacement else { return }
        composerReplacement?.removeFromSuperview()
        composerView.removeFromSuperview()
        composerContainer.addArrangedSubview(replacement)
        composerReplacement = replacement
        view.setNeedsLayout()
    }

    func restoreComposer() {
        guard let replacement = composerReplacement else { return }
        replacement.removeFromSuperview()
        composerReplacement = nil
        composerContainer.addArrangedSubview(composerView)
        view.setNeedsLayout()
    }

    private(set) var composerReplacement: UIView?

    func applyTimeline(items: [Item], isScreenSettled: Bool) {
        let contentChanged = items != listView.items
        let headerHeight = timelineHeaderHeight

        let resolved = resolveTimelineAnchor(items: items)
        let anchor = resolved.anchor

        let transition: TimelineTransition =
            (resolved.isOwnSend || isScreenSettled)
                && contentChanged
                && (anchor == .auto || anchor == .pinToBottom)
                ? .animated
                : .immediate

        let contentInset = targetContentInset()
        listView.apply(
            TimelineListTransaction(
                items: items,
                anchor: anchor,
                transition: transition,
                contentInset: contentInset,
                headerHeight: headerHeight
            )
        )
        syncScrollIndicatorInset(bottom: contentInset.bottom)
        startPendingSendFlight()
    }

    private func startPendingSendFlight() {
        guard let rowID = pendingSendFlightRowID else { return }
        pendingSendFlightRowID = nil
        let sourceFrame = ownSendSourceFrame
        ownSendSourceFrame = nil

        guard let sourceFrame,
              let rowView = listView.mountedRowView(forID: rowID) as? ChatMessageRowView else {
            return
        }
        rowView.layoutIfNeeded()
        sendFlight.start(
            rowID: rowID,
            rowView: rowView,
            sourceFrame: sourceFrame
        )
    }

    private func resolveTimelineAnchor(items: [Item]) -> (anchor: TimelineAnchor, isOwnSend: Bool) {
        if let reveal = pendingReveal {
            if let item = items.first(where: reveal.matches) {
                pendingReveal = nil
                preservedHistoryAnchor = nil
                didRevealRow(item)
                return (.item(id: item.timelineRowID, alignment: .center), false)
            }
            if reveal.attempts < Self.maximumRevealHistoryAttempts, canLoadMoreHistory {
                pendingReveal?.attempts += 1
                if preservedHistoryAnchor == nil {
                    preservedHistoryAnchor = listView.visibleAnchor()
                }
                loadMoreHistory()
            } else if !canLoadMoreHistory || reveal.attempts >= Self.maximumRevealHistoryAttempts {
                pendingReveal = nil
            }
        }

        if let preservedHistoryAnchor,
           items.contains(where: { $0.timelineRowID == preservedHistoryAnchor.id }) {
            self.preservedHistoryAnchor = nil
            return (.content(preservedHistoryAnchor), false)
        }

        if let ownSendAt {
            if CACurrentMediaTime() - ownSendAt > ChatScreenLayout.ownSendBottomWindow {
                self.ownSendAt = nil
                self.ownSendSourceFrame = nil
            } else if let last = items.last,
                      isOutgoingRow(last),
                      !listView.items.contains(where: { $0.timelineRowID == last.timelineRowID }) {
                self.ownSendAt = nil
                pendingSendFlightRowID = ownSendSourceFrame != nil && ownSendFlies(last) ? last.timelineRowID : nil
                if pendingSendFlightRowID == nil {
                    ownSendSourceFrame = nil
                }
                return (.pinToBottom, true)
            }
        }

        return (resolveAnchor(items: items), false)
    }

    func isOutgoingRow(_ item: Item) -> Bool { false }

    func revealRow(where matches: @escaping (Item) -> Bool) {
        if let item = listView.items.first(where: matches) {
            pendingReveal = nil
            listView.apply(
                TimelineListTransaction(
                    items: listView.items,
                    anchor: .item(id: item.timelineRowID, alignment: .center),
                    transition: .animated
                )
            )
            didRevealRow(item)
            return
        }

        guard canLoadMoreHistory else { return }
        pendingReveal = PendingReveal(matches: matches, attempts: 1)
        if preservedHistoryAnchor == nil {
            preservedHistoryAnchor = listView.visibleAnchor()
        }
        loadMoreHistory()
    }

    func didRevealRow(_ item: Item) {}

    func targetContentInset() -> UIEdgeInsets {
        var contentInset = listView.contentInset
        contentInset.bottom = keyboard?.timelineBottomInset ?? ChatLayout.bottomContentInset
        return contentInset
    }

    func updateBottomInset(_ transition: ChatKeyboardChoreographer.EdgeTransition = .tracked) {
        let contentInset = targetContentInset()
        var motion: ChatKeyboardMotion?
        switch transition {
        case .tracked:
            break
        case .immediate:
            listView.cancelViewportMotion()
        case let .animated(keyboardMotion):
            motion = keyboardMotion
        }
        let listView = listView
        listView.applyViewport(
            contentInset: contentInset,
            motion: motion.map { motion in
                TimelineViewportMotion(duration: motion.duration) { keyPath, from in
                    motion.additiveAnimation(keyPath: keyPath, from: from, for: listView)
                }
            }
        )
        syncScrollIndicatorInset(bottom: contentInset.bottom)
        didUpdateBottomInset(motion: motion)
    }

    func didUpdateBottomInset(motion: ChatKeyboardMotion?) {}

    private func syncScrollIndicatorInset(bottom: CGFloat) {
        guard abs(listView.verticalScrollIndicatorInsets.bottom - bottom) > 0.5 else { return }
        listView.verticalScrollIndicatorInsets.bottom = bottom
    }

    private func maybeLoadHistory() {
        guard canLoadMoreHistory, preservedHistoryAnchor == nil else { return }
        let threshold = -listView.adjustedContentInset.top + ChatScreenLayout.historyPrefetchDistance
        guard listView.contentOffset.y <= threshold else { return }

        preservedHistoryAnchor = listView.visibleAnchor()
        loadMoreHistory()
    }

    func cancelPreservedHistoryAnchor() {
        preservedHistoryAnchor = nil
    }

    func performComposerSend() {
        beginOwnSend()
    }

    func noteOwnSendWithoutFlight() {
        ownSendSourceFrame = nil
        ownSendAt = CACurrentMediaTime()
    }

    private func beginOwnSend() {
        let text = composerView.textView.text ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasComposerAttachment else { return }

        if sendCreatesNewRow {
            ownSendSourceFrame = composerView.sendTransitionSourceFrame(in: view)
            ownSendAt = CACurrentMediaTime()
        }

        composerView.textView.text = ""
        composerView.updateUITextState()

        keyboard?.panelWillMove()
        UIView.animate(
            withDuration: TelegramTextInputComposerView.heightChangeDuration,
            delay: 0.0,
            options: [
                .beginFromCurrentState,
                .curveEaseInOut,
                .allowUserInteraction,
                .overrideInheritedDuration,
                .overrideInheritedCurve
            ],
            animations: { self.view.layoutIfNeeded() }
        )

        handleSend(body: text)
    }

    func animateComposerHeightChange() {
        keyboard?.panelWillMove()
        UIView.animate(
            withDuration: 0.25,
            delay: 0.0,
            options: [.overrideInheritedDuration, .overrideInheritedCurve]
        ) {
            self.composerContainer.layoutIfNeeded()
        }
    }

    func finishSendFlight() {
        sendFlight.finish()
    }

    private(set) weak var messageContextMenu: ChatMessageContextMenu?

    func presentMessageContextMenu(
        for rowView: ChatMessageRowView,
        isOutgoing: Bool,
        shrinksToFit: Bool = false,
        reactions: ChatContextMenuReactions?,
        actions: [ChatContextMenuAction]
    ) {
        endTextSelection()
        guard messageContextMenu == nil,
              reactions != nil || !actions.isEmpty,
              let window = view.window,
              let snapshot = rowView.makeBubbleSnapshot() else {
            return
        }

        let frame = rowView.bubbleFrame(in: window)
        let rowID = rowView.rowID
        view.endEditing(true)

        var source = ChatContextMenuSource(
            snapshot: snapshot,
            frameInWindow: frame,
            isOutgoing: isOutgoing,
            setSourceHidden: { [weak self] hidden in
                (self?.listView.mountedRowView(forID: rowID) as? ChatMessageRowView)?
                    .setBubbleHiddenForContextMenu(hidden)
            },
            currentFrameInWindow: { [weak self] in
                guard let self,
                      let row = self.listView.mountedRowView(forID: rowID) as? ChatMessageRowView,
                      let window = row.window else {
                    return nil
                }
                return row.bubbleFrame(in: window)
            }
        )
        source.shrinksToFit = shrinksToFit

        messageContextMenu = ChatMessageContextMenu.present(
            in: window,
            source: source,
            reactions: reactions,
            actions: actions
        )
    }

    func dismissMessageContextMenu() {
        messageContextMenu?.dismiss()
    }

    func landReactionFlight(_ flight: ChatReactionFlight?, key: String, inRowWithID rowID: String) {
        guard let flight else { return }
        guard let target = chosenReactionButton(forKey: key, inRowWithID: rowID) else {
            flight.dissolve()
            return
        }
        target.setEmojiHidden(true)
        flight.land(on: { [weak self, weak target] in
            guard let self, let target, let window = self.view.window,
                  self.chosenReactionButton(forKey: key, inRowWithID: rowID) === target else {
                return nil
            }
            return target.emojiLandingFrame(in: window)
        }, completion: { [weak target] landed in
            target?.setEmojiHidden(false)
            if landed {
                target?.bumpEmoji(peak: 1.15)
            }
        })
    }

    private func chosenReactionButton(forKey key: String, inRowWithID rowID: String) -> ChatReactionButtonView? {
        guard let row = listView.mountedRowView(forID: rowID) as? ChatMessageRowView,
              let chip = row.reactionButton(forKey: key),
              chip.reaction?.isChosen == true,
              chip.window != nil else {
            return nil
        }
        return chip
    }

    private var textSelectionRowID: String?

    func beginTextSelection(inRowWithID rowID: String) {
        endTextSelection()
        guard let row = listView.mountedRowView(forID: rowID) as? ChatMessageRowView,
              row.beginTextSelection() else {
            return
        }
        textSelectionRowID = rowID
    }

    func endTextSelection() {
        guard let rowID = textSelectionRowID else { return }
        textSelectionRowID = nil
        (listView.mountedRowView(forID: rowID) as? ChatMessageRowView)?.endTextSelection()
    }

    private func handleBackgroundTap() {
        endTextSelection()
        guard composerView.textView.isFirstResponder else { return }
        view.endEditing(true)
    }
}
