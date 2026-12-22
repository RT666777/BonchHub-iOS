import SwiftUI
import UIKit

struct PhotoViewerChromeState {
    private(set) var isHiddenByUser = false
    var isSuppressed: Bool

    init(isSuppressed: Bool = true) {
        self.isSuppressed = isSuppressed
    }

    var isVisible: Bool { !isHiddenByUser && !isSuppressed }

    var isStatusBarHidden: Bool { isHiddenByUser }

    mutating func toggle() {
        isHiddenByUser.toggle()
    }

    static let animation: Animation = .easeInOut(duration: 0.22)

    static func animation(suppressing suppressed: Bool) -> Animation? {
        suppressed ? nil : animation
    }
}

struct PhotoViewerHeader: Equatable {
    var title: String?
    var subtitle: String?

    init(title: String? = nil, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    func lines(index: Int, count: Int) -> (title: String?, subtitle: String?) {
        let counter = count > 1 ? "\(index + 1) из \(count)" : nil
        guard let title else { return (counter, counter == nil ? subtitle : nil) }
        let subtitle = [counter, subtitle].compactMap { $0 }.joined(separator: " · ")
        return (title, subtitle.isEmpty ? nil : subtitle)
    }
}

struct GalleryAction: Identifiable {
    enum Placement {
        case leading
        case center
        case trailing
    }

    struct Confirmation {
        let message: String
        let actionTitle: String
    }

    let id: String
    let systemImage: String
    let title: String
    var placement: Placement = .trailing
    var isDestructive = false
    var confirmation: Confirmation? = nil
    var closesViewer = false
    let perform: @MainActor (GalleryPhoto) async -> GalleryActionOutcome
}

enum GalleryActionOutcome: Equatable {
    case none
    case done(String)
    case failure(String)
}

typealias PhotoViewerClose = (_ then: (() -> Void)?) -> Void

@MainActor
final class PhotoViewerAfterClose {
    var action: (() -> Void)?
}

struct PhotoViewerScaffold<Content: View, Accessory: View>: View {
    private let header: PhotoViewerHeader
    private let index: Int
    private let count: Int
    private let chrome: PhotoViewerChromeState
    private let actions: [GalleryAction]
    private let currentPhoto: GalleryPhoto?
    private let onClose: PhotoViewerClose
    private let content: Content
    private let accessory: Accessory

    init(
        header: PhotoViewerHeader = PhotoViewerHeader(),
        index: Int = 0,
        count: Int = 1,
        chrome: PhotoViewerChromeState,
        actions: [GalleryAction] = [],
        currentPhoto: GalleryPhoto? = nil,
        onClose: @escaping PhotoViewerClose,
        @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.header = header
        self.index = index
        self.count = count
        self.chrome = chrome
        self.actions = actions
        self.currentPhoto = currentPhoto
        self.onClose = onClose
        self.content = content()
        self.accessory = accessory()
    }

    private var hasAccessory: Bool { Accessory.self != EmptyView.self }

    @Environment(\.photoViewerBars) private var bars

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .overlay {
                if let bars {
                    PhotoViewerChromeLayer(
                        insets: bars.insets,
                        isVisible: chrome.isVisible,
                        hasBottomBar: hasAccessory || !actions.isEmpty,
                        accessory: accessory
                    )
                }
            }
            .onChange(of: barsState, initial: true) {
                let lines = header.lines(index: index, count: count)
                bars?.apply(PhotoViewerBarsConfiguration(
                    title: lines.title,
                    subtitle: lines.subtitle,
                    isVisible: chrome.isVisible,
                    isYieldingToMotion: chrome.isSuppressed,
                    isStatusBarHidden: chrome.isStatusBarHidden,
                    actions: actions,
                    currentPhoto: currentPhoto,
                    onClose: onClose
                ))
            }
            .environment(\.colorScheme, .dark)
    }

    private var barsState: PhotoViewerBarsState {
        PhotoViewerBarsState(
            header: header,
            index: index,
            count: count,
            isVisible: chrome.isVisible,
            isStatusBarHidden: chrome.isStatusBarHidden,
            actionIDs: actions.map(\.id),
            photoID: currentPhoto?.id
        )
    }
}

private struct PhotoViewerChromeLayer<Accessory: View>: View {
    @ObservedObject var insets: PhotoViewerBarInsets
    let isVisible: Bool
    let hasBottomBar: Bool
    let accessory: Accessory

    var body: some View {
        VStack(spacing: 0) {
            ChromeScrim(edge: .top)
                .frame(height: insets.top + 24)
                .allowsHitTesting(false)
            Spacer(minLength: 0)
            if hasBottomBar {
                accessory
                    .frame(maxWidth: .infinity, minHeight: 24)
                    .padding(.bottom, insets.bottom)
                    .background {
                        ChromeScrim(edge: .bottom).allowsHitTesting(false)
                    }
            }
        }
        .ignoresSafeArea()
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
    }
}

extension PhotoViewerScaffold where Accessory == EmptyView {
    init(
        header: PhotoViewerHeader = PhotoViewerHeader(),
        index: Int = 0,
        count: Int = 1,
        chrome: PhotoViewerChromeState,
        actions: [GalleryAction] = [],
        currentPhoto: GalleryPhoto? = nil,
        onClose: @escaping PhotoViewerClose,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            header: header,
            index: index,
            count: count,
            chrome: chrome,
            actions: actions,
            currentPhoto: currentPhoto,
            onClose: onClose,
            content: content,
            accessory: { EmptyView() }
        )
    }
}

private struct PhotoViewerBarsState: Equatable {
    let header: PhotoViewerHeader
    let index: Int
    let count: Int
    let isVisible: Bool
    let isStatusBarHidden: Bool
    let actionIDs: [String]
    let photoID: String?
}

struct PhotoPager<Page: View>: View {
    let count: Int
    @Binding var selectedIndex: Int
    let pageSize: CGSize
    @ViewBuilder let page: (Int) -> Page

    @State private var scrolledIndex: Int?
    @State private var isScrolling = false

    init(count: Int, selectedIndex: Binding<Int>, pageSize: CGSize, @ViewBuilder page: @escaping (Int) -> Page) {
        self.count = count
        _selectedIndex = selectedIndex
        self.pageSize = pageSize
        self.page = page
        _scrolledIndex = State(initialValue: selectedIndex.wrappedValue)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    page(index)
                        .frame(width: pageSize.width, height: pageSize.height)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $scrolledIndex)
        .onScrollPhaseChange { _, phase in
            isScrolling = phase != .idle
            guard phase == .idle, let scrolledIndex, scrolledIndex != selectedIndex else { return }
            selectedIndex = scrolledIndex
        }
        .onChange(of: selectedIndex) { _, index in
            guard !isScrolling, scrolledIndex != index else { return }
            withAnimation(.snappy(duration: 0.35)) {
                scrolledIndex = index
            }
        }
        .modifier(NoScrollEdgeEffect())
        .ignoresSafeArea()
    }
}

private struct NoScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .all)
        } else {
            content
        }
    }
}

struct PhotoViewerCaption: View {
    let text: String

    @State private var isExpanded = false

    var body: some View {
        Group {
            if isExpanded {
                ViewThatFits(in: .vertical) {
                    fullText
                    ScrollView {
                        fullText
                    }
                    .scrollIndicators(.hidden)
                }
                .frame(maxHeight: PhotoTransitionCoordinator.hostBounds.height / 3, alignment: .bottom)
            } else {
                Text(verbatim: text)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.body)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.snappy) { isExpanded.toggle() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private var fullText: some View {
        Text(verbatim: text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ChromeScrim: View {
    let edge: VerticalEdge

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.5), location: 0),
                .init(color: .black.opacity(0.25), location: 0.55),
                .init(color: .black.opacity(0), location: 1)
            ],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
    }
}
