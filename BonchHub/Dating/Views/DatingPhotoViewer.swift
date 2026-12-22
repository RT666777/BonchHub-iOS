import SwiftUI

struct DatingPhotoViewer: View {
    let photos: [DatingPhoto]
    @Binding var selection: Int

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TabView(selection: $selection) {
            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                Color.clear
                    .aspectRatio(DatingMetrics.photoAspect, contentMode: .fit)
                    .overlay { DatingPhotoView(photo: photo) }
                    .clipShape(.rect(cornerRadius: 20))
                    .padding(.horizontal, 8)
                    .tag(index)
                    .accessibilityLabel("Фото \(index + 1) из \(photos.count)")
            }
        }
        .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 30, height: 30)
            }
            .datingGlassCircleButtonStyle()
            .controlSize(.large)
            .padding(16)
            .accessibilityLabel("Закрыть")
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
    }
}

struct DatingPhotoViewerRequest: Identifiable {
    let id = UUID()
    let photos: [DatingPhoto]
    var index: Int

    var sourceID: String { photos.indices.contains(index) ? photos[index].id : "photo" }
}

extension View {
    func datingPhotoViewer(
        _ request: Binding<DatingPhotoViewerRequest?>,
        in namespace: Namespace.ID,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        fullScreenCover(item: request) { opened in
            DatingPhotoViewer(
                photos: opened.photos,
                selection: Binding(
                    get: { request.wrappedValue?.index ?? opened.index },
                    set: { request.wrappedValue?.index = $0 }
                )
            )
            .navigationTransition(.zoom(sourceID: request.wrappedValue?.sourceID ?? opened.sourceID, in: namespace))
        }
        .onChange(of: request.wrappedValue?.index) { old, new in
            guard old != nil, let new, let photos = request.wrappedValue?.photos,
                  photos.indices.contains(new) else { return }
            scrollProxy.scrollTo(photos[new].id, anchor: .center)
        }
    }
}
