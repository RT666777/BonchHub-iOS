import SwiftUI
import PhotosUI
import CoreImage.CIFilterBuiltins

private enum SUTBrand {
    static let orangeTop = Color(red: 239.0 / 255.0,
                                 green: 135.0 / 255.0,
                                 blue: 51.0 / 255.0)

    static let orangeBottom = orangeTop

    static let bandGradient = LinearGradient(
        colors: [orangeTop, orangeBottom],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let bandInk = Color(red: 0.11, green: 0.11, blue: 0.12)

    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1)
            : .white
    })

    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.96, alpha: 1)
            : UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
    })

    static let secondaryInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.62, alpha: 1)
            : UIColor(red: 0.45, green: 0.45, blue: 0.47, alpha: 1)
    })

    static let photoPlaceholder = Color(uiColor: UniversityCardView.photoPlaceholderColor)

    static let cardBorder = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(white: 0, alpha: 0.06)
    })
}

struct UniversityCardView: View {
    let name: String
    let role: String
    let group: String?
    let idNumber: String?
    let avatarURL: String?
    var isAvatarBusy: Bool = false
    let statusEmojiURL: String?
    var badges: [UserBadge] = []
    var badgesOwnerUserId: String? = nil
    var badgesIsSelf: Bool = false

    var avatarSelection: Binding<PhotosPickerItem?>? = nil
    var onAvatarDelete: (() -> Void)? = nil
    var followersCount: Int? = nil
    var friendsBand: UniversityCardFriendsBand? = nil
    var onEmojiTap: () -> Void = {}

    var stickers: [UniversityCardSticker] = []

    var presenceUserId: String? = nil

    @State private var isAvatarPickerPresented = false
    @Environment(\.displayScale) private var displayScale
    @Environment(\.universityCardFinishMask) private var finishMask
    private var isFinishMask: Bool { finishMask == .color || finishMask == .classes }
    private var isOffscreen: Bool { finishMask != .none }

    private let universityName = "Санкт-Петербургский государственный университет телекоммуникаций им. проф. М.А. Бонч-Бруевича"

    static let aspectRatio: CGFloat = 1.65
    static let maxWidth: CGFloat = 420
    static let photoSize = CGSize(width: 100, height: 120)
    static let photoCornerRadius: CGFloat = 11
    static let photoPlaceholderColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.24, alpha: 1)
            : UIColor(red: 0.95, green: 0.95, blue: 0.96, alpha: 1)
    }
    private var photoWidth: CGFloat { Self.photoSize.width }
    private var photoHeight: CGFloat { Self.photoSize.height }

    static func photoPixelSize(displayScale: CGFloat) -> CGSize {
        CGSize(width: photoSize.width * displayScale, height: photoSize.height * displayScale)
    }
    static let headerHeight: CGFloat = 52
    static let footerHeight: CGFloat = 36
    static let cornerRadius: CGFloat = 18
    static let bodyPadding = CGSize(width: 14, height: 11)
    private var headerHeight: CGFloat { Self.headerHeight }

    static func zones(height: CGFloat) -> (headerBottom: CGFloat, footerTop: CGFloat, photo: CGRect) {
        let content = max(height, headerHeight + footerHeight + photoSize.height + bodyPadding.height * 2)
        let top = (height - content) / 2
        return (
            headerBottom: top + headerHeight,
            footerTop: top + content - footerHeight,
            photo: CGRect(
                origin: CGPoint(x: bodyPadding.width, y: top + headerHeight + bodyPadding.height),
                size: photoSize
            )
        )
    }

    static func cardFrame(in bounds: CGRect) -> CGRect {
        let width = min(bounds.width, maxWidth, bounds.height * aspectRatio)
        let height = width / aspectRatio
        return CGRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
    }
    private var footerHeight: CGFloat { Self.footerHeight }

    var body: some View {
        card
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
    }

    private var card: some View {
        Color.clear
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            .overlay {
                if finishMask == .none || finishMask == .snapshot {
                    cardBase
                }
            }
            .overlay {
                if finishMask != .stickers, finishMask != .stickerMaterial {
                    VStack(spacing: 0) {
                        headerBand
                        bodySection
                            .frame(maxHeight: .infinity)
                        footerBand
                    }
                }
            }
            .overlay {
                if !stickers.isEmpty, finishMask != .color, finishMask != .classes {
                    UniversityCardStickersLayer(stickers: stickers)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                    .stroke(isOffscreenMask ? Color.clear : SUTBrand.cardBorder, lineWidth: 0.5)
            )
    }

    private var isOffscreenMask: Bool { isFinishMask || finishMask == .stickers || finishMask == .stickerMaterial }

    private var cardBase: some View {
        GeometryReader { geometry in
            let zones = Self.zones(height: geometry.size.height)
            ZStack(alignment: .top) {
                SUTBrand.surface
                SUTBrand.bandGradient
                    .frame(height: max(0, zones.headerBottom))
                    .frame(maxHeight: .infinity, alignment: .top)
                SUTBrand.bandGradient
                    .frame(height: max(0, geometry.size.height - zones.footerTop))
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    private var headerBand: some View {
        HStack(alignment: .center, spacing: 12) {
            SPbGUTWordmark(style: .onOrange, size: 21)
                .layoutPriority(1)

            Rectangle()
                .fill(ink(Color.white.opacity(0.45), .divider))
                .frame(width: 1, height: 34)

            Text(universityName.uppercased())
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(ink(SUTBrand.bandInk, .text))
                .lineSpacing(1.5)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .frame(height: headerHeight)
    }

    private var bodySection: some View {
        HStack(alignment: .top, spacing: 14) {
            avatar

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(ink(SUTBrand.ink, .text))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .finishAwareAnchor(.name, isMask: isOffscreen)

                    if let statusEmojiURL {
                        if isFinishMask {
                            Color.clear.frame(width: 20, height: 20)
                        } else {
                            Button(action: onEmojiTap) {
                                StatusEmojiView(urlString: statusEmojiURL)
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    UserBadgesRow(badges: badges, ownerUserId: badgesOwnerUserId, isSelf: badgesIsSelf)
                        .opacity(isFinishMask ? 0 : 1)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(role)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(ink(SUTBrand.ink.opacity(0.85), .text))
                        .lineLimit(1)
                        .layoutPriority(1)
                        .finishAwareAnchor(.role, isMask: isOffscreen)

                    if let presenceUserId, !isOffscreen {
                        PresenceStatusText(
                            userId: presenceUserId,
                            offlineColor: SUTBrand.secondaryInk
                        )
                        .profileExpansionAnchor(.presence)
                    }
                }

                if let group, !group.isEmpty {
                    Text(group)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(ink(SUTBrand.secondaryInk, .text))
                }

                Spacer(minLength: 4)

                SPbGUTWordmark(style: .onLight, size: 12)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                BarcodeView(value: Self.barcodeValue(idNumber: idNumber, name: name))
                    .frame(height: 30)
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(ink(SUTBrand.ink, .barcode))
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, Self.bodyPadding.width)
        .padding(.vertical, Self.bodyPadding.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var avatar: some View {
        if isFinishMask {
            Color.clear.frame(width: photoWidth, height: photoHeight)
        } else if let avatarSelection {
            editableAvatar(selection: avatarSelection)
                .disabled(isAvatarBusy)
        } else {
            avatarVisual
                .fullScreenPhoto(url: avatarURL, shape: .roundedRect(11))
        }
    }

    @ViewBuilder
    private func editableAvatar(selection: Binding<PhotosPickerItem?>) -> some View {
        if avatarURL != nil, let onAvatarDelete {
            Menu {
                Button {
                    isAvatarPickerPresented = true
                } label: {
                    Label("Выбрать фото", systemImage: "photo.on.rectangle")
                }
                Button(role: .destructive, action: onAvatarDelete) {
                    Label("Удалить фото", systemImage: "trash")
                }
            } label: {
                avatarVisual
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .photosPicker(isPresented: $isAvatarPickerPresented, selection: selection, matching: .images)
        } else {
            PhotosPicker(selection: selection, matching: .images) {
                avatarVisual
            }
            .buttonStyle(.plain)
        }
    }

    private var avatarVisual: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(SUTBrand.photoPlaceholder)

            avatarContent

            if isAvatarBusy {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.black.opacity(0.35))
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: photoWidth, height: photoHeight)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .finishAwareAnchor(.photo, isMask: isOffscreen)
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var avatarContent: some View {
        if let avatarURL, let url = URL(string: avatarURL) {
            CachedAsyncImage(url: url, pixelSize: Self.photoPixelSize(displayScale: displayScale)) { phase in
                switch phase {
                case .success(let image, _):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                default:
                    avatarPlaceholder
                }
            }
        } else {
            avatarPlaceholder
        }
    }

    private var avatarPlaceholder: some View {
        Text(initials)
            .font(.system(size: 36, weight: .bold, design: .rounded))
            .foregroundStyle(SUTBrand.orangeBottom)
    }

    private var initials: String {
        let components = name
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
        if let first = components.first?.first {
            if components.count > 1, let second = components.last?.first {
                return "\(first)\(second)".uppercased()
            }
            return String(first).uppercased()
        }
        return "?"
    }

    private var footerBand: some View {
        HStack {
            Text(role.uppercased())
                .font(.system(size: 15, weight: .heavy, design: .serif))
                .foregroundStyle(ink(SUTBrand.ink, .emblem))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)

            Spacer(minLength: 12)

            if let friendsBand {
                bandButton(action: friendsBand.onTap) {
                    friendsLabel(friendsBand)
                }
            } else if let followersCount {
                followersLabel(followersCount)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, hasBandButton ? 0 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .frame(height: footerHeight)
    }

    private var hasBandButton: Bool {
        friendsBand != nil
    }

    @ViewBuilder
    private func bandButton<Label: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        let content = label()
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        if isOffscreen {
            content
        } else {
            Button(action: action) { content }
                .buttonStyle(CardBandButtonStyle())
        }
    }

    private func friendsLabel(_ band: UniversityCardFriendsBand) -> some View {
        HStack(spacing: 6) {
            Group {
                if band.friends == 0 {
                    if band.isOwn {
                        Text("Найти друзей")
                            .font(.system(size: 13, weight: .semibold))
                    } else {
                        followersLabel(band.followers)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        bandNumber(band.friends)
                        Text(" \(FeedFormat.plural(band.friends, "друг", "друга", "друзей")) · ")
                            .font(.system(size: 13, weight: .medium))
                        bandNumber(band.followers)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        "\(band.friends) \(FeedFormat.plural(band.friends, "друг", "друга", "друзей")), "
                            + "\(band.followers) \(FeedFormat.plural(band.followers, "подписчик", "подписчика", "подписчиков"))"
                    )
                }
            }
            .foregroundStyle(ink(SUTBrand.ink, .text))
            .lineLimit(1)
            .fixedSize()

            if band.unseenRequests > 0 {
                Text(FeedFormat.count(band.unseenRequests))
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Capsule().fill(Color.red))
                    .opacity(isFinishMask ? 0 : 1)
                    .contentTransition(.numericText(value: Double(band.unseenRequests)))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy, value: band)
    }

    private func bandNumber(_ value: Int) -> some View {
        Text(FeedFormat.count(value))
            .font(.system(size: 14, weight: .heavy))
            .contentTransition(.numericText(value: Double(value)))
    }

    private func followersLabel(_ count: Int) -> some View {
        let word = FeedFormat.plural(count, "подписчик", "подписчика", "подписчиков")
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            bandNumber(count)
            Text(" \(word)")
                .font(.system(size: 13, weight: .medium))
        }
        .foregroundStyle(ink(SUTBrand.ink, .text))
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .animation(.snappy, value: count)
    }
}

struct UniversityCardFriendsBand: Equatable {
    let friends: Int
    let followers: Int
    var unseenRequests = 0
    var isOwn = false
    let onTap: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.friends == rhs.friends && lhs.followers == rhs.followers
            && lhs.unseenRequests == rhs.unseenRequests && lhs.isOwn == rhs.isOwn
    }
}

private struct CardBandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.black.opacity(configuration.isPressed ? 0.12 : 0))
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.25), value: configuration.isPressed)
    }
}

enum UniversityCardFinishMaskMode {
    case none
    case color
    case classes
    case stickers
    case stickerMaterial
    case snapshot
}

enum UniversityCardFinishClass {
    case text
    case emblem
    case barcode
    case divider

    var maskColor: Color {
        switch self {
        case .text: Color(.sRGB, red: 0.3, green: 0.4, blue: 1)
        case .emblem: Color(.sRGB, red: 1, green: 1, blue: 0)
        case .barcode: Color(.sRGB, red: 0.8, green: 1, blue: 0)
        case .divider: Color(.sRGB, red: 0.6, green: 0.5, blue: 0)
        }
    }
}

extension EnvironmentValues {
    @Entry var universityCardFinishMask: UniversityCardFinishMaskMode = .none
}

extension UniversityCardView {
    fileprivate func ink(_ color: Color, _ finishClass: UniversityCardFinishClass) -> Color {
        finishMask == .classes ? finishClass.maskColor : color
    }
}

private extension View {
    @ViewBuilder
    func finishAwareAnchor(_ anchor: ProfileExpansionAnchor, isMask: Bool) -> some View {
        if isMask {
            self
        } else {
            profileExpansionAnchor(anchor)
        }
    }
}

struct SPbGUTWordmark: View {
    enum Style {
        case onLight
        case onOrange
    }

    let style: Style
    var size: CGFloat = 22
    @Environment(\.universityCardFinishMask) private var finishMask

    private var spbColor: Color {
        if finishMask == .classes { return UniversityCardFinishClass.emblem.maskColor }
        switch style {
        case .onLight: return SUTBrand.ink
        case .onOrange: return SUTBrand.bandInk
        }
    }

    private var gutColor: Color {
        if finishMask == .classes { return UniversityCardFinishClass.emblem.maskColor }
        switch style {
        case .onLight: return SUTBrand.orangeBottom
        case .onOrange: return .white
        }
    }

    private var wavesColor: Color {
        if finishMask == .classes { return UniversityCardFinishClass.emblem.maskColor }
        switch style {
        case .onLight: return SUTBrand.orangeBottom
        case .onOrange: return .white
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: size * 0.12) {
            Text("СПб")
                .font(.system(size: size, weight: .bold, design: .serif))
                .foregroundStyle(spbColor)

            Text("ГУТ")
                .font(.system(size: size, weight: .heavy, design: .serif))
                .foregroundStyle(gutColor)

            SUTWaves(color: wavesColor)
                .frame(width: size * 0.92, height: size * 1.18)
                .padding(.leading, size * 0.05)
        }
        .fixedSize()
    }
}

struct SUTWaves: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let h = size.height
            let centerY = h / 2
            let heightFractions: [CGFloat] = [0.56, 0.78, 1.0]
            let step = 0.15 * h
            let leftPadding = 0.04 * h

            for (index, fraction) in heightFractions.enumerated() {
                let waveHeight = h * fraction
                let tipX = leftPadding + CGFloat(index) * step
                let top = centerY - waveHeight / 2
                let bottom = centerY + waveHeight / 2

                let outerControl = CGPoint(x: tipX + 0.46 * waveHeight, y: centerY)
                let innerControl = CGPoint(x: tipX + 0.27 * waveHeight, y: centerY)

                var path = Path()
                path.move(to: CGPoint(x: tipX, y: top))
                path.addQuadCurve(to: CGPoint(x: tipX, y: bottom), control: outerControl)
                path.addQuadCurve(to: CGPoint(x: tipX, y: top), control: innerControl)
                path.closeSubpath()

                context.fill(path, with: .color(color))
            }
        }
    }
}

extension UniversityCardView {
    nonisolated static func barcodeValue(idNumber: String?, name: String) -> String {
        idNumber ?? name
    }

    nonisolated static func prepareBarcode(idNumber: String?, name: String) async {
        let value = barcodeValue(idNumber: idNumber, name: name)
        await Task.detached(priority: .utility) {
            _ = BarcodeGenerator.shared.code128(from: value)
        }.value
    }
}

struct BarcodeView: View {
    let value: String
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geometry in
            let pixels = Int((geometry.size.width * displayScale).rounded())
            if let image = BarcodeGenerator.shared.code128(from: value, pixelWidth: pixels, scale: displayScale) {
                Image(uiImage: image)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
            } else {
                Color.clear
            }
        }
    }
}

nonisolated private final class BarcodeGenerator: @unchecked Sendable {
    static let shared = BarcodeGenerator()

    private let context = CIContext()
    private let lock = NSLock()
    private var patterns: [String: [Bool]] = [:]
    private var images: [String: UIImage] = [:]

    func code128(from string: String) -> [Bool]? {
        if let cached = lock.withLock({ patterns[string] }) { return cached }

        let payload = string.isEmpty ? " " : string
        let filter = CIFilter.code128BarcodeGenerator()
        filter.message = Data(payload.utf8)
        filter.quietSpace = 1

        guard let output = filter.outputImage,
              let cgImage = context.createCGImage(output, from: output.extent)
        else { return nil }

        let width = cgImage.width
        var row = [UInt8](repeating: 0, count: width * 4)
        guard let bitmap = CGContext(
            data: &row, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        bitmap.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: 1))
        let pattern = (0..<width).map { row[$0 * 4] < 128 }
        lock.withLock { patterns[string] = pattern }
        return pattern
    }

    func code128(from string: String, pixelWidth: Int, scale: CGFloat) -> UIImage? {
        guard pixelWidth > 0, scale > 0 else { return nil }
        let key = "\(pixelWidth)@\(scale)|\(string)"
        if let cached = lock.withLock({ images[key] }) { return cached }
        guard let pattern = code128(from: string), !pattern.isEmpty else { return nil }

        var pixels = [UInt8](repeating: 0, count: pixelWidth * 4)
        for x in 0..<pixelWidth {
            let module = min(pattern.count - 1, Int((Double(x) + 0.5) * Double(pattern.count) / Double(pixelWidth)))
            if pattern[module] {
                pixels[x * 4] = 255
                pixels[x * 4 + 1] = 255
                pixels[x * 4 + 2] = 255
                pixels[x * 4 + 3] = 255
            }
        }
        guard let bitmap = CGContext(
            data: &pixels, width: pixelWidth, height: 1, bitsPerComponent: 8, bytesPerRow: pixelWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = bitmap.makeImage() else { return nil }

        let image = UIImage(cgImage: cgImage, scale: scale, orientation: .up).withRenderingMode(.alwaysTemplate)
        lock.withLock {
            if images.count > 16 { images.removeAll() }
            images[key] = image
        }
        return image
    }
}

enum StudentCardID {
    static func numericId(from source: String, digits: Int = 9) -> String? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var hash: UInt64 = 1469598103934665603
        for byte in trimmed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }

        let modulo = UInt64(pow(10.0, Double(digits)))
        let value = hash % modulo
        return String(format: "%0\(digits)d", value)
    }
}

enum StudentCardRole {
    static func resolve(_ rawRole: String?) -> String {
        let trimmed = rawRole?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty,
              trimmed.caseInsensitiveCompare("Пользователь") != .orderedSame else {
            return "Студент"
        }
        return trimmed
    }
}
