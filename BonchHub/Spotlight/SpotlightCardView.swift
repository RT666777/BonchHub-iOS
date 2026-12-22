import SwiftUI

@MainActor
final class SpotlightCardHandlers {
    var close: () -> Void = {}
    var action: () -> Void = {}
    var done: () -> Void = {}
}

struct SpotlightCardView: View {
    let spotlight: Spotlight
    let artwork: SpotlightArtwork?
    let bottomInset: CGFloat
    let hasAction: Bool
    let form: SpotlightFormModel?
    let handlers: SpotlightCardHandlers

    @State private var textHeight: CGFloat = 320
    @State private var formHeight: CGFloat = 480
    @State private var didMeasureForm = false
    @FocusState private var focusedField: String?

    private static let fadeHeight: CGFloat = 150
    private static let horizontalPadding: CGFloat = 24
    private static let readableWidth: CGFloat = 560
    private static let topClearance: CGFloat = 64

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                backdrop
                legibility
                if let form {
                    formLayer(form)
                } else {
                    text
                }
            }
            .ignoresSafeArea()
            .toolbar {
                closeItem
                phoneKeyboardItem
            }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ToolbarContentBuilder
    private var closeItem: some ToolbarContent {
        if #available(iOS 26.0, *) {
            DismissToolbarItem(.close) { handlers.close() }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button { handlers.close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.ultraThinMaterial, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(DismissKind.close.title)
            }
        }
    }

    @ViewBuilder
    private var backdrop: some View {
        if let artwork {
            fill(Image(uiImage: artwork.photo))
        } else {
            SpotlightPlainBackdrop()
        }
    }

    @ViewBuilder
    private var legibility: some View {
        let covered = coveredHeight + Self.fadeHeight
        if let artwork {
            fill(Image(uiImage: artwork.backdrop).interpolation(.high))
                .mask(alignment: .bottom) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: Self.fadeHeight / covered),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: covered)
                }
        }
        Color.clear
            .overlay(alignment: .bottom) {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0), location: 0),
                        .init(color: .black.opacity(0.32), location: Self.fadeHeight / covered),
                        .init(color: .black.opacity(0.56), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: covered)
            }
            .clipped()
            .allowsHitTesting(false)
    }

    private func fill(_ image: Image) -> some View {
        Color.clear
            .overlay { image.resizable().scaledToFill() }
            .clipped()
            .accessibilityHidden(true)
    }

    private var coveredHeight: CGFloat {
        guard let form else { return textHeight }
        return formHeight + formBottomPadding(lift: form.keyboardLift) + form.keyboardLift
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if hasAction, let action = spotlight.action {
                SpotlightPrimaryButton(title: action.title, isBusy: false, action: handlers.action)
                    .padding(.top, 26)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: Self.readableWidth, alignment: .leading)
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.bottom, bottomInset + (hasAction ? 14 : 26))
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let eyebrow = spotlight.eyebrow, !eyebrow.isEmpty {
                Text(eyebrow)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .padding(.bottom, 6)
            }

            Text(spotlight.title)
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
                .lineLimit(4)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)

            Text(spotlight.body)
                .font(.body)
                .foregroundStyle(.white.opacity(0.86))
                .lineSpacing(2)
                .lineLimit(12)
                .padding(.top, 10)
        }
        .multilineTextAlignment(.leading)
    }

    private func formBottomPadding(lift: CGFloat) -> CGFloat {
        lift > 0 ? 16 : bottomInset + 14
    }

    private func formLayer(_ model: SpotlightFormModel) -> some View {
        let lift = model.keyboardLift
        return GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    formContent(model)
                        .frame(maxWidth: Self.readableWidth, alignment: .leading)
                        .padding(.horizontal, Self.horizontalPadding)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            measureForm(height)
                        }
                        .padding(.top, Self.topClearance)
                        .padding(.bottom, formBottomPadding(lift: lift))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: max(0, geometry.size.height - lift), alignment: .bottom)
                }
                .safeAreaPadding(.bottom, lift)
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.topClearance - 6)
                        Color.black
                    }
                    .ignoresSafeArea()
                }
                .onChange(of: focusedField) { _, key in reveal(key, in: proxy) }
                .onChange(of: model.keyboardLift) { reveal(focusedField, in: proxy) }
            }
        }
    }

    @ViewBuilder
    private func formContent(_ model: SpotlightFormModel) -> some View {
        if model.phase == .sent {
            SpotlightFormSuccess(
                title: model.form.successTitle,
                message: model.form.successBody,
                done: handlers.done
            )
            .transition(.blurReplace)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                header
                SpotlightFormFields(model: model, focus: $focusedField) {
                    submit(model)
                }
                .padding(.top, 24)
            }
            .transition(.blurReplace)
        }
    }

    private func submit(_ model: SpotlightFormModel) {
        Task {
            let problem = await model.submit()
            if model.phase == .sent {
                focusedField = nil
            } else if let problem,
                      let field = model.form.fields.first(where: { $0.key == problem }),
                      field.kind != .choice, field.kind != .consent {
                focusedField = problem
            } else if problem != nil {
                focusedField = nil
            }
        }
    }

    private func measureForm(_ height: CGFloat) {
        guard didMeasureForm else {
            formHeight = height
            didMeasureForm = true
            return
        }
        withAnimation(.smooth(duration: 0.35)) { formHeight = height }
    }

    private func reveal(_ key: String?, in proxy: ScrollViewProxy) {
        guard let key else { return }
        withAnimation(.smooth(duration: 0.3)) {
            proxy.scrollTo(key)
        }
    }

    @ToolbarContentBuilder
    private var phoneKeyboardItem: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            if let key = focusedField, form?.form.fields.first(where: { $0.key == key })?.kind == .phone {
                Spacer()
                Button("Готово") { focusedField = nil }
                    .fontWeight(.semibold)
            }
        }
    }
}

private struct SpotlightPlainBackdrop: View {
    var body: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.6, 0.4], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: [
                .indigo, .blue, .cyan,
                .blue, .indigo, .blue,
                .black, .indigo, .black,
            ]
        )
        .overlay(Color.black.opacity(0.25))
        .accessibilityHidden(true)
    }
}
