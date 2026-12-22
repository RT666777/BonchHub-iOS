import OSLog
import SwiftUI
import UIKit

struct OnboardingView: View {
    let release: OnboardingRelease
    var tint: Color = .blue
    var hidesBezels: Bool = false
    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex = 0
    @State private var isFinishing = false
    @FocusState private var focusedField: OnboardingProfileField?

    private let profileSetup: OnboardingProfileSetupModel?
    private let settings: OnboardingSettingsModel?
    private let liveScreens: [UIView]
    private let slides: [OnboardingSlide]
    private let screenshots: [UIImage?]
    private let intro: OnboardingIntroContent?

    private static let panelHeight: CGFloat = 210
    private static let panelTopPadding: CGFloat = 20
    private static let panelSpacing: CGFloat = 10

    init(
        release: OnboardingRelease,
        profileSetup: OnboardingProfileSetupModel? = nil,
        profilePreview: UIView? = nil,
        settings: OnboardingSettingsModel? = nil,
        settingsPreview: UIView? = nil,
        tint: Color = .blue,
        hidesBezels: Bool = false,
        onComplete: @escaping () -> Void
    ) {
        var slides = release.intro.map { [OnboardingSlide.intro($0)] } ?? []
        slides += release.pages.map(OnboardingSlide.feature)
        let setupPage = profileSetup == nil ? nil : release.profileSetup
        if let setupPage {
            slides.append(.profileSetup(setupPage))
        }
        let settingsPage = settings == nil ? nil : release.settings
        if let settingsPage {
            slides.append(.settings(settingsPage))
        }
        precondition(!slides.isEmpty, "Онбординг без страниц показывать нечего")

        self.release = release
        self.profileSetup = setupPage == nil ? nil : profileSetup
        self.settings = settingsPage == nil ? nil : settings
        self.liveScreens = [
            setupPage == nil ? nil : profilePreview,
            settingsPage == nil ? nil : settingsPreview
        ].compactMap { $0 }
        self.slides = slides
        self.tint = tint
        self.hidesBezels = hidesBezels
        self.onComplete = onComplete
        self.intro = release.intro.map { page in
            OnboardingIntroContent(page: page, version: Self.appVersion, features: release.pages)
        }
        self.screenshots = release.pages.map { page in
            let image = UIImage(named: page.screenshotName)
            if image == nil {
                OnboardingLog.logger.error("Нет скриншота онбординга «\(page.screenshotName, privacy: .public)» в Assets.xcassets")
            }
            return image
        }
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            screenshotView
                .padding(.top, 35)
                .padding(.horizontal, 30)
                .padding(.bottom, 220)
                .allowsHitTesting(false)
                .accessibilityHidden(!isOnIntro)
                .ignoresSafeArea(.keyboard)

            if isEditing {
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { focusedField = nil }
                    .ignoresSafeArea()
            }

            bottomPanel

            topFade

            topBar
                .ignoresSafeArea(.keyboard)
        }
        .background(Color.black.ignoresSafeArea())
        .contentShape(.rect)
        .gesture(pageSwipeGesture, including: isEditing ? .subviews : .all)
        .animation(panelAnimation, value: isEditing)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .preferredColorScheme(.dark)
    }

    private var currentSlide: OnboardingSlide {
        slides[currentIndex]
    }

    private var isLastPage: Bool {
        currentIndex == slides.count - 1
    }

    private var isOnIntro: Bool {
        if case .intro = currentSlide { return true }
        return false
    }

    private var isOnProfileSetup: Bool {
        if case .profileSetup = currentSlide { return true }
        return false
    }

    private var isOnSettings: Bool {
        if case .settings = currentSlide { return true }
        return false
    }

    private var isEditing: Bool {
        focusedField != nil
    }

    private var isSaving: Bool {
        profileSetup?.phase == .saving || settings?.phase == .saving
    }

    private var animation: Animation {
        reduceMotion
            ? .easeInOut(duration: OnboardingMotion.reducedDuration)
            : .interpolatingSpring(duration: OnboardingMotion.springDuration, bounce: 0, initialVelocity: 0)
    }

    private var panelAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)
    }

    private var bottomPanel: some View {
        OnboardingPanelLayout(
            minHeight: isEditing ? 0 : Self.panelHeight - Self.panelTopPadding,
            spacing: Self.panelSpacing,
            slackAboveFirst: isOnSettings
        ) {
            if !isEditing {
                textContentView
                    .transition(.onboardingBlurFade)
            }

            if isOnProfileSetup, let profileSetup {
                OnboardingProfileSetupForm(
                    model: profileSetup,
                    focus: $focusedField,
                    tint: tint
                )
                .transition(
                    .onboardingBlurFade.combined(with: .scale(scale: 0.96, anchor: .bottom))
                )
            }

            if isOnSettings, let settings {
                OnboardingSettingsForm(model: settings, tint: tint)
                    .padding(.horizontal, 30)
                    .transition(
                        .onboardingBlurFade.combined(with: .scale(scale: 0.96, anchor: .bottom))
                    )
            }

            if !isEditing {
                indicatorView
                    .transition(.onboardingBlurFade)
            }

            continueButton
        }
        .padding(.top, Self.panelTopPadding)
        .padding(.horizontal, 15)
        .padding(.bottom, isEditing ? 12 : 0)
        .background {
            bottomPanelBackdrop(blurRadius: 18)
        }
    }

    private var screenshotView: some View {
        OnboardingMock(
            intro: intro,
            screenshots: screenshots,
            liveScreens: liveScreens,
            pageIndex: currentIndex,
            zoomScale: currentSlide.zoomScale,
            zoomAnchor: currentSlide.zoomAnchor,
            showsBezel: !hidesBezels,
            reduceMotion: reduceMotion
        )
    }

    private var textContentView: some View {
        slideText(currentSlide)
            .hidden()
        .overlay {
            GeometryReader { proxy in
                let size = proxy.size

                HStack(alignment: .top, spacing: 0) {
                    ForEach(slides.indices, id: \.self) { index in
                        let isActive = currentIndex == index

                        slideText(slides[index])
                            .frame(width: size.width)
                            .compositingGroup()
                            .blur(radius: isActive ? 0 : 30)
                            .opacity(isActive ? 1 : 0)
                            .accessibilityElement(children: .combine)
                            .accessibilityHidden(!isActive)
                    }
                }
                .frame(width: size.width, alignment: .leading)
                .offset(x: -CGFloat(currentIndex) * size.width)
            }
        }
    }

    private func slideText(_ slide: OnboardingSlide) -> some View {
        VStack(spacing: 6) {
            Text(slide.title)
                .font(.title2)
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)

            if let subtitle = slide.subtitle {
                Text(subtitle)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var indicatorView: some View {
        HStack(spacing: 6) {
            ForEach(slides.indices, id: \.self) { index in
                let isActive = currentIndex == index

                Capsule()
                    .fill(.white.opacity(isActive ? 1 : 0.4))
                    .frame(width: isActive ? 25 : 6, height: 6)
            }
        }
        .padding(.bottom, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Страница \(currentIndex + 1) из \(slides.count)")
    }

    private var continueButton: some View {
        Button(action: goForward) {
            ZStack {
                Text(continueTitle)
                    .fontWeight(.medium)
                    .contentTransition(.numericText())
                    .opacity(isSaving ? 0 : 1)

                if isSaving {
                    ProgressView()
                        .tint(.white)
                        .transition(.opacity)
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .animation(.smooth(duration: 0.3), value: continueTitle)
            .animation(.smooth(duration: 0.2), value: isSaving)
        }
        .tint(tint)
        .onboardingProminentButtonStyle()
        .padding(.horizontal, 30)
        .disabled(isFinishing || isSaving || !canContinue)
    }

    private var continueTitle: String {
        if case let .intro(page) = currentSlide {
            return page.continueTitle
        }
        if case let .settings(page) = currentSlide {
            return page.saveTitle
        }
        guard isLastPage else { return release.continueTitle }
        if case let .profileSetup(page) = currentSlide, profileSetup?.hasChanges == true {
            return page.saveTitle
        }
        return release.finishTitle
    }

    private var canContinue: Bool {
        guard isOnProfileSetup, let profileSetup, profileSetup.hasChanges else { return true }
        return profileSetup.canSave
    }

    private var topBar: some View {
        HStack {
            backButton
            Spacer(minLength: 0)
            if case let .profileSetup(page) = currentSlide {
                skipButton(title: page.skipTitle)
                    .transition(.onboardingBlurFade)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func skipButton(title: String) -> some View {
        Button(action: skip) {
            Text(title)
                .font(.system(size: 17, weight: .medium))
                .padding(.horizontal, 16)
                .frame(height: 44)
                .onboardingCapsuleBackground()
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(isFinishing || isSaving)
    }

    private var backButton: some View {
        Button(action: goBack) {
            Image(systemName: "chevron.left")
                .font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 44)
                .onboardingCircleBackground()
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Назад")
        .opacity(currentIndex == 0 ? 0 : 1)
        .disabled(currentIndex == 0 || isFinishing || isSaving)
        .accessibilityHidden(currentIndex == 0)
    }

    private var pageSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                let horizontal = value.translation.width
                guard abs(horizontal) > abs(value.translation.height),
                      abs(horizontal) > 50 else { return }

                if horizontal < 0 {
                    guard !isLastPage else { return }
                    goForward()
                } else {
                    goBack()
                }
            }
    }

    private func goForward() {
        guard !isFinishing, !isSaving else { return }
        switch currentSlide {
        case .profileSetup where isLastPage:
            if let profileSetup {
                saveAndAdvance(hadChanges: profileSetup.hasChanges, save: profileSetup.save)
                return
            }
        case .settings:
            if let settings {
                saveAndAdvance(hadChanges: settings.hasChanges, save: settings.save)
                return
            }
        default:
            break
        }
        advance()
    }

    private func advance() {
        guard !isLastPage else {
            finish()
            return
        }
        withAnimation(animation) {
            currentIndex += 1
        }
    }

    private func goBack() {
        guard !isFinishing, !isSaving, currentIndex > 0 else { return }
        focusedField = nil
        withAnimation(animation) {
            currentIndex -= 1
        }
    }

    private func skip() {
        guard !isFinishing, !isSaving else { return }
        focusedField = nil
        finish()
    }

    private func finish() {
        isFinishing = true
        onComplete()
    }

    private func saveAndAdvance(hadChanges: Bool, save: @escaping () async -> Bool) {
        focusedField = nil
        Task {
            guard await save() else {
                HapticManager.shared.notification(.error)
                return
            }
            if hadChanges {
                HapticManager.shared.notification(.success)
            }
            advance()
        }
    }

    private var backdropDimming: Double {
        isOnProfileSetup || isOnSettings ? 0.72 : 0.5
    }

    private func bottomPanelBackdrop(blurRadius radius: CGFloat) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                Rectangle()
                    .fill(.clear)
                    .glassEffect(.clear.tint(.black.opacity(backdropDimming)), in: .rect)
            } else {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.black.opacity(backdropDimming))
            }
        }
        .blur(radius: radius)
        .padding([.horizontal, .bottom], -radius * 2)
        .opacity(currentSlide.zoomScale > 1 ? 1 : 0)
        .ignoresSafeArea()
    }

    private var topFade: some View {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.45),
                .init(color: .black.opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 150)
        .frame(maxHeight: .infinity, alignment: .top)
        .opacity(currentSlide.fadesTop ? 1 : 0)
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

private extension View {
    @ViewBuilder
    func onboardingProminentButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
        }
    }

    @ViewBuilder
    func onboardingCircleBackground() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .circle)
        } else {
            background(.ultraThinMaterial, in: .circle)
        }
    }

    @ViewBuilder
    func onboardingCapsuleBackground() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .capsule)
        } else {
            background(.ultraThinMaterial, in: .capsule)
        }
    }
}

private enum OnboardingSlide {
    case intro(OnboardingIntroPage)
    case feature(OnboardingPage)
    case profileSetup(OnboardingProfileSetupPage)
    case settings(OnboardingSettingsPage)

    var title: String {
        switch self {
        case let .intro(page): page.title
        case let .feature(page): page.title
        case let .profileSetup(page): page.title
        case let .settings(page): page.title
        }
    }

    var subtitle: String? {
        switch self {
        case let .intro(page): page.subtitle
        case let .feature(page): page.subtitle
        case let .profileSetup(page): page.subtitle
        case .settings: nil
        }
    }

    var zoomScale: CGFloat {
        switch self {
        case .intro: 1
        case let .feature(page): page.zoomScale
        case let .profileSetup(page): page.zoomScale
        case let .settings(page): page.zoomScale
        }
    }

    var zoomAnchor: UnitPoint {
        switch self {
        case .intro: .center
        case let .feature(page): page.zoomAnchor
        case let .profileSetup(page): page.zoomAnchor
        case let .settings(page): page.zoomAnchor
        }
    }

    var fadesTop: Bool {
        zoomScale > 1 && zoomAnchor.y > 0.5
    }
}

private struct OnboardingPanelLayout: Layout {
    var minHeight: CGFloat
    var spacing: CGFloat
    var slackAboveFirst = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        return CGSize(width: width, height: max(naturalHeight(width: width, subviews: subviews), minHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = self.heights(width: bounds.width, subviews: subviews)
        let slack = max(0, bounds.height - naturalHeight(heights))
        var y = bounds.minY + (slackAboveFirst ? slack : 0)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.midX, y: y),
                anchor: .top,
                proposal: ProposedViewSize(width: bounds.width, height: heights[index])
            )
            y += heights[index] + spacing
            if index == 0, !slackAboveFirst { y += slack }
        }
    }

    private func heights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    private func naturalHeight(width: CGFloat, subviews: Subviews) -> CGFloat {
        naturalHeight(heights(width: width, subviews: subviews))
    }

    private func naturalHeight(_ heights: [CGFloat]) -> CGFloat {
        guard !heights.isEmpty else { return 0 }
        return heights.reduce(0, +) + spacing * CGFloat(heights.count - 1)
    }
}

nonisolated enum OnboardingLog {
    static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BonchHub",
        category: "onboarding"
    )
}
