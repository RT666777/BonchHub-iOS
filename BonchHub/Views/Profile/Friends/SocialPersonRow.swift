import SwiftUI

struct SocialPersonRow<Trailing: View, Below: View>: View {
    let person: SocialPerson
    var subtitle: String?
    var isNew = false
    var isCompactTrailing = false
    var onOpen: () -> Void
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var below: () -> Below
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize && !isCompactTrailing }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AvatarView(url: person.avatarUrl, name: person.name, size: 40)
                .presenceDot(
                    userId: person.isSelf ? nil : person.userId,
                    diameter: 12,
                    ringColor: Color(.secondarySystemGroupedBackground)
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(person.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if isNew {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 8, height: 8)
                            .accessibilityLabel("Новая")
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if isStacked {
                    trailing()
                        .padding(.top, 6)
                }
                below()
            }
            .listRowSeparatorStartsHere()

            Spacer(minLength: 8)

            if !isStacked {
                trailing()
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityAction(named: "Открыть профиль", onOpen)
    }
}

extension SocialPersonRow where Below == EmptyView {
    init(
        person: SocialPerson,
        subtitle: String?,
        isNew: Bool = false,
        isCompactTrailing: Bool = false,
        onOpen: @escaping () -> Void,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.init(
            person: person,
            subtitle: subtitle,
            isNew: isNew,
            isCompactTrailing: isCompactTrailing,
            onOpen: onOpen,
            trailing: trailing,
            below: { EmptyView() }
        )
    }
}

extension SocialPerson {
    var defaultSubtitle: String? {
        if let group, !group.trimmingCharacters(in: .whitespaces).isEmpty { return group }
        return username.map(Username.display)
    }
}

struct SocialRowButton: View {
    @ScaledMetric(relativeTo: .subheadline) private var iconSide: CGFloat = 32

    enum Kind {
        case filled
        case tinted
        case gray
    }

    let title: String
    var systemImage: String? = nil
    let kind: Kind
    var isBusy = false
    var accessibilityTitle: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage, title.isEmpty {
                    Image(systemName: systemImage)
                        .accessibilityLabel(Text(accessibilityTitle))
                } else if let systemImage {
                    Label(title, systemImage: systemImage)
                } else {
                    Text(title)
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .opacity(isBusy ? 0 : 1)
            .overlay {
                if isBusy { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, isIconOnly ? 0 : 14)
            .frame(width: isIconOnly ? iconSide : nil, height: isIconOnly ? iconSide : nil)
            .frame(minHeight: 30)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
        }
        .buttonStyle(SocialRowButtonPressStyle())
        .disabled(isBusy)
    }

    private var isIconOnly: Bool { systemImage != nil && title.isEmpty }

    private var foreground: Color {
        switch kind {
        case .filled: return .white
        case .tinted: return .accentColor
        case .gray: return .primary
        }
    }

    private var background: Color {
        switch kind {
        case .filled: return .accentColor
        case .tinted: return Color.accentColor.opacity(0.15)
        case .gray: return Color(.tertiarySystemFill)
        }
    }
}

private struct SocialRowButtonPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.2), value: configuration.isPressed)
    }
}

struct SocialRelationButton: View {
    let person: SocialPerson
    var isBusy = false
    let onAction: (SocialAction) -> Void

    var body: some View {
        if person.isSelf {
            EmptyView()
        } else {
            switch person.relation?.status ?? .none {
            case .none:
                SocialRowButton(title: "Добавить", kind: .tinted, isBusy: isBusy) { onAction(.follow) }
            case .following:
                SocialRowButton(title: "Заявка", kind: .gray, isBusy: isBusy) { onAction(.unfollow) }
            case .follower:
                SocialRowButton(title: "Принять", kind: .filled, isBusy: isBusy) { onAction(.follow) }
            case .friends:
                Image(systemName: "person.crop.circle.badge.checkmark")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("У вас в друзьях")
            }
        }
    }
}
