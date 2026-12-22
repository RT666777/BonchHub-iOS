import SwiftUI

struct AvatarView: View {
    let url: String?
    let name: String
    let size: CGFloat

    @State private var image: UIImage?
    @State private var shownURL: String?
    @State private var isLoading = false

    init(url: String?, name: String, size: CGFloat) {
        self.url = url
        self.name = name
        self.size = size
        let image = Self.memoryImage(for: url)
        _image = State(initialValue: image)
        _shownURL = State(initialValue: image == nil ? nil : url)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                fallbackView
                    .overlay {
                        if isLoading {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.5)
                        }
                    }
            }
        }
        .task(id: url) {
            await loadImage()
        }
    }
    
    private static func memoryImage(for url: String?) -> UIImage? {
        guard let url, let imageURL = URL(string: url) else { return nil }
        return ImageCacheService.shared.memoryImage(for: imageURL)
    }

    private func loadImage() async {
        guard let urlString = url, let imageURL = URL(string: urlString) else {
            image = nil
            shownURL = nil
            isLoading = false
            return
        }

        if shownURL == urlString, image != nil { return }

        if let cachedImage = ImageCacheService.shared.memoryImage(for: imageURL) {
            image = cachedImage
            shownURL = urlString
            isLoading = false
            return
        }

        if image == nil {
            isLoading = true
        }

        let loadedImage = await ImageCacheService.shared.image(for: imageURL)
        await MainActor.run {
            guard let loadedImage else {
                self.isLoading = false
                return
            }

            withAnimation(.easeOut(duration: 0.2)) {
                self.image = loadedImage
                self.isLoading = false
            }
            self.shownURL = urlString
        }
    }
    
    private var fallbackView: some View {
        ZStack {
            Circle()
                .fill(AvatarPlaceholderStyle.swiftUIGradient(for: name))
                .frame(width: size, height: size)
            
            Text(initials)
                .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundColor(.white)
        }
    }
    
    private var initials: String {
        let components = name.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        if let first = components.first?.first {
            if components.count > 1, let second = components.last?.first {
                return "\(first)\(second)".uppercased()
            }
            return String(first).uppercased()
        }
        return "?"
    }
}

extension View {
    func listRowSeparatorStartsHere() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}
