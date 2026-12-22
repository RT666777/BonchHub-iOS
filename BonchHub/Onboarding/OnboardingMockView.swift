import SwiftUI
import UIKit

final class OnboardingMockView: UIView {
    private static let assetSize = CGSize(width: 450, height: 920)
    private static let windowSize = CGSize(width: 402, height: 874)
    private static let windowOrigin = CGPoint(x: 24, y: 23)
    private static let windowCornerRadius: CGFloat = 62
    private static let pageSpacing: CGFloat = 12
    private static let offstageShift: CGFloat = 0.55
    private static let offstageScale: CGFloat = 0.9

    private let mockView = UIView()
    private let screenView = UIView()
    private let stripView = UIView()
    private let bezelView = UIImageView()
    private var pageViews: [UIView] = []
    private var introView: OnboardingIntroView?

    private var pageIndex = 0
    private var pageStep: CGFloat = 0
    private var laidOutSize: CGSize = .zero
    private var zoom: CGFloat = 1
    private var zoomAnchor = CGPoint(x: 0.5, y: 0.5)
    private var reduceMotion = false

    var showsBezel: Bool = true {
        didSet { bezelView.isHidden = !showsBezel }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .clear
        isUserInteractionEnabled = false

        screenView.backgroundColor = .black
        screenView.clipsToBounds = true
        screenView.layer.cornerCurve = .continuous

        stripView.layer.anchorPoint = .zero
        stripView.layer.position = .zero

        bezelView.image = UIImage(named: "OnboardingDeviceFrame")
        bezelView.contentMode = .scaleToFill

        screenView.addSubview(stripView)
        mockView.addSubview(screenView)
        mockView.addSubview(bezelView)
        addSubview(mockView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setPages(intro: OnboardingIntroContent?, screenshots: [UIImage?], liveScreens: [UIView]) {
        introView?.removeFromSuperview()
        introView = intro.map { OnboardingIntroView(content: $0) }
        if let introView {
            addSubview(introView)
        }

        pageViews.forEach { $0.removeFromSuperview() }
        pageViews = screenshots.map { screenshot in
            let view = UIImageView(image: screenshot)
            view.contentMode = .scaleAspectFill
            view.clipsToBounds = true
            view.backgroundColor = .black
            return view
        }
        pageViews += liveScreens.map { liveScreen in
            OnboardingLiveScreenView(content: liveScreen, designSize: Self.windowSize)
        }
        pageViews.forEach(stripView.addSubview)
        laidOutSize = .zero
        setNeedsLayout()
    }

    func setPage(
        _ index: Int,
        zoom: CGFloat,
        anchor: CGPoint,
        animated: Bool,
        reduceMotion: Bool
    ) {
        let changed = index != pageIndex || zoom != self.zoom || anchor != zoomAnchor
        pageIndex = index
        self.zoom = zoom
        zoomAnchor = anchor
        self.reduceMotion = reduceMotion
        introView?.reduceMotion = reduceMotion
        guard changed else { return }
        applyGeometry(animated: animated && window != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size

        let scale = min(
            bounds.width / Self.assetSize.width,
            bounds.height / Self.assetSize.height
        )
        let mockSize = CGSize(
            width: Self.assetSize.width * scale,
            height: Self.assetSize.height * scale
        )
        let window = CGRect(
            x: Self.windowOrigin.x * scale,
            y: Self.windowOrigin.y * scale,
            width: Self.windowSize.width * scale,
            height: Self.windowSize.height * scale
        )

        mockView.bounds = CGRect(origin: .zero, size: mockSize)
        mockView.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        introView?.bounds = CGRect(origin: .zero, size: bounds.size)
        introView?.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        bezelView.frame = mockView.bounds
        screenView.frame = window
        screenView.layer.cornerRadius = Self.windowCornerRadius * scale

        pageStep = window.width + Self.pageSpacing
        stripView.bounds = CGRect(
            x: 0,
            y: 0,
            width: max(pageStep * CGFloat(pageViews.count) - Self.pageSpacing, window.width),
            height: window.height
        )
        for (index, view) in pageViews.enumerated() {
            view.frame = CGRect(
                x: pageStep * CGFloat(index),
                y: 0,
                width: window.width,
                height: window.height
            )
        }

        applyGeometry(animated: false)
    }

    private func applyGeometry(animated: Bool) {
        let values: [(CALayer, String, NSObject)] = [
            (mockView.layer, "transform", NSValue(caTransform3D: mockTransform())),
            (mockView.layer, "opacity", NSNumber(value: isShowingIntro ? 0 : 1)),
            (stripView.layer, "transform", NSValue(caTransform3D: CATransform3DMakeTranslation(-stripOffset(), 0, 0)))
        ] + introValues()

        introView?.accessibilityElementsHidden = !isShowingIntro

        guard animated else {
            values.forEach { OnboardingMotion.set($0, $1, to: $2) }
            return
        }

        CATransaction.begin()
        for (layer, keyPath, target) in values {
            OnboardingMotion.animate(layer, keyPath, to: target, reduceMotion: reduceMotion, in: self)
        }
        CATransaction.commit()
    }

    private var introPageCount: Int {
        introView == nil ? 0 : 1
    }

    private var isShowingIntro: Bool {
        pageIndex < introPageCount
    }

    private func introValues() -> [(CALayer, String, NSObject)] {
        guard let introView else { return [] }
        let transform = isShowingIntro ? CATransform3DIdentity : offstageTransform(direction: -1)
        return [
            (introView.layer, "transform", NSValue(caTransform3D: transform)),
            (introView.layer, "opacity", NSNumber(value: isShowingIntro ? 1 : 0))
        ]
    }

    private func offstageTransform(direction: CGFloat) -> CATransform3D {
        guard !reduceMotion else { return CATransform3DIdentity }
        return CATransform3DConcat(
            CATransform3DMakeScale(Self.offstageScale, Self.offstageScale, 1),
            CATransform3DMakeTranslation(direction * bounds.width * Self.offstageShift, 0, 0)
        )
    }

    private func stripOffset() -> CGFloat {
        pageStep * CGFloat(max(0, pageIndex - introPageCount))
    }

    private func mockTransform() -> CATransform3D {
        guard !isShowingIntro else { return offstageTransform(direction: 1) }
        guard zoom != 1 else { return CATransform3DIdentity }
        let anchor = CGPoint(x: zoomAnchor.x * bounds.width, y: zoomAnchor.y * bounds.height)
        let offset = CGPoint(x: anchor.x - bounds.midX, y: anchor.y - bounds.midY)
        return CATransform3DConcat(
            CATransform3DMakeScale(zoom, zoom, 1),
            CATransform3DMakeTranslation(offset.x * (1 - zoom), offset.y * (1 - zoom), 0)
        )
    }
}

private final class OnboardingLiveScreenView: UIView {
    private let content: UIView
    private let designSize: CGSize

    init(content: UIView, designSize: CGSize) {
        self.content = content
        self.designSize = designSize
        super.init(frame: .zero)
        clipsToBounds = true
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let scale = bounds.width / designSize.width
        content.transform = .identity
        content.bounds = CGRect(origin: .zero, size: designSize)
        content.center = CGPoint(x: bounds.midX, y: bounds.midY)
        content.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

struct OnboardingMock: UIViewRepresentable {
    var intro: OnboardingIntroContent?
    let screenshots: [UIImage?]
    var liveScreens: [UIView] = []
    let pageIndex: Int
    let zoomScale: CGFloat
    let zoomAnchor: UnitPoint
    var showsBezel: Bool = true
    var reduceMotion: Bool = false

    func makeUIView(context: Context) -> OnboardingMockView {
        let view = OnboardingMockView()
        view.showsBezel = showsBezel
        view.setPages(intro: intro, screenshots: screenshots, liveScreens: liveScreens)
        view.setPage(
            pageIndex,
            zoom: zoomScale,
            anchor: anchorPoint,
            animated: false,
            reduceMotion: reduceMotion
        )
        return view
    }

    func updateUIView(_ view: OnboardingMockView, context: Context) {
        view.showsBezel = showsBezel
        let animated = context.transaction.animation != nil
            && !context.transaction.disablesAnimations
        view.setPage(
            pageIndex,
            zoom: zoomScale,
            anchor: anchorPoint,
            animated: animated,
            reduceMotion: reduceMotion
        )
    }

    private var anchorPoint: CGPoint {
        CGPoint(x: zoomAnchor.x, y: zoomAnchor.y)
    }
}

@MainActor
final class OnboardingLiveScreen {
    private let host: UIHostingController<AnyView>

    var view: UIView { host.view }

    init<Content: View>(_ content: Content) {
        host = UIHostingController(rootView: AnyView(content))
        host.safeAreaRegions = []
        host.overrideUserInterfaceStyle = .light
        host.view.isUserInteractionEnabled = false
    }

    func attach(to parent: UIViewController) {
        parent.addChild(host)
        host.didMove(toParent: parent)
    }
}
