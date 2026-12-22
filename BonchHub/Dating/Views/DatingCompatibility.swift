import SwiftUI

extension View {
    func datingGlassButtonStyle() -> some View {
        modifier(DatingButtonStyleModifier(kind: .glass))
    }

    func datingProminentButtonStyle() -> some View {
        modifier(DatingButtonStyleModifier(kind: .prominent))
    }

    func datingGlassCircleButtonStyle() -> some View {
        modifier(DatingButtonStyleModifier(kind: .circle))
    }
}

private struct DatingButtonStyleModifier: ViewModifier {
    enum Kind {
        case glass
        case prominent
        case circle
    }

    let kind: Kind

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            switch kind {
            case .glass:
                content.buttonStyle(.glass)
            case .prominent:
                content.buttonStyle(.glassProminent)
            case .circle:
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
            }
        } else {
            switch kind {
            case .glass:
                content
                    .buttonStyle(.bordered)
                    .tint(.primary)
            case .prominent:
                content.buttonStyle(.borderedProminent)
            case .circle:
                content.buttonStyle(DatingMaterialCircleButtonStyle())
            }
        }
    }
}

private struct DatingMaterialCircleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(7)
            .background(.regularMaterial, in: .circle)
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

struct DatingConfirmButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .confirm, action: action)
        } else {
            Button("Готово", action: action)
                .fontWeight(.semibold)
        }
    }
}

extension View {
    func datingGlass<S: Shape>(
        interactive: Bool = false,
        tint: Color? = nil,
        in shape: S
    ) -> some View {
        modifier(DatingGlassModifier(interactive: interactive, tint: tint, shape: shape))
    }

    func datingGlassID(_ id: String, in namespace: Namespace.ID) -> some View {
        modifier(DatingGlassIDModifier(id: id, namespace: namespace))
    }

    func datingGlassGroup(spacing: CGFloat? = nil) -> some View {
        modifier(DatingGlassGroupModifier(spacing: spacing))
    }
}

private struct DatingGlassModifier<S: Shape>: ViewModifier {
    let interactive: Bool
    let tint: Color?
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint),
                in: shape
            )
        } else {
            content.background {
                ZStack {
                    shape.fill(.regularMaterial)
                    if let tint { shape.fill(tint) }
                }
                .shadow(color: .black.opacity(interactive ? 0.15 : 0), radius: 10, y: 3)
            }
        }
    }
}

private struct DatingGlassIDModifier: ViewModifier {
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
    }
}

private struct DatingGlassGroupModifier: ViewModifier {
    let spacing: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    func datingBar<Bar: View>(
        edge: VerticalEdge,
        barBackground: Bool = true,
        @ViewBuilder content: () -> Bar
    ) -> some View {
        modifier(DatingBarModifier(edge: edge, barBackground: barBackground, bar: content()))
    }

    func datingNavigationSubtitle(title: String, subtitle: String) -> some View {
        modifier(DatingSubtitleModifier(title: title, subtitle: subtitle))
    }

    func datingSoftBottomEdge() -> some View {
        modifier(DatingSoftBottomEdgeModifier())
    }
}

private struct DatingBarModifier<Bar: View>: ViewModifier {
    let edge: VerticalEdge
    let barBackground: Bool
    let bar: Bar

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.safeAreaBar(edge: edge) { bar }
        } else if barBackground {
            content.safeAreaInset(edge: edge) {
                bar
                    .padding(.top, edge == .bottom ? 8 : 0)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
            }
        } else {
            content.safeAreaInset(edge: edge) { bar }
        }
    }
}

private struct DatingSubtitleModifier: ViewModifier {
    let title: String
    let subtitle: String

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
        } else {
            content
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text(title).font(.headline)
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
        }
    }
}

private struct DatingSoftBottomEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            content
        }
    }
}
