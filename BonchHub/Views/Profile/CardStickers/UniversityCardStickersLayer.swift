import SwiftUI

struct UniversityCardStickersLayer: View {
    let stickers: [UniversityCardSticker]
    @Environment(\.universityCardFinishMask) private var finishMask

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack(alignment: .topLeading) {
                ForEach(stickers) { sticker in
                    if let image = sticker.image {
                        let side = sticker.placement.size * width
                        artwork(image, sticker: sticker)
                            .frame(width: side, height: side)
                            .rotationEffect(.radians(sticker.placement.rotation))
                            .position(x: sticker.placement.x * width, y: sticker.placement.y * height)
                    }
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func artwork(_ image: CGImage, sticker: UniversityCardSticker) -> some View {
        let picture = Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
        if finishMask == .stickerMaterial {
            let color = sticker.material.maskColor
            Color(.sRGB, red: color.red, green: color.green, blue: sticker.isSettling ? 1 : 0)
                .mask(picture)
        } else {
            picture
        }
    }
}
