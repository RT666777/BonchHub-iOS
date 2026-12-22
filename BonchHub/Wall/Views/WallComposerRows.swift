import SwiftUI
import UIKit

struct WallComposerRows: View {
    @ObservedObject var composer: WallComposer
    let placeholder: String
    var focus: FocusState<WallField?>.Binding
    let field: WallField
    let onSubmit: () -> Void
    var onCancelEditing: () -> Void = {}

    @StateObject private var photoGallery = PhotoGalleryPresentation()
    @State private var photoPicker = PhotoAttachmentPicker()
    @State private var isExpandedByFocus = false
    @State private var showsPhotoStrip = false

    private static let spacing: CGFloat = 12

    private var isFocused: Bool { focus.wrappedValue == field }

    private var isExpanded: Bool {
        isExpandedByFocus || composer.hasContent || composer.isEditing
    }

    var body: some View {
        if composer.isEditing {
            editingBanner
                .composerRow(top: Self.spacing, bottom: 0)
        }

        textRow
            .composerRow(top: Self.spacing, bottom: Self.spacing)

        if showsPhotoStrip {
            PostPhotoStrip(
                attachments: composer.photos,
                gallery: photoGallery,
                onPickLibrary: { presenter in
                    photoPicker.selectionLimit = composer.photos.remainingSlots
                    photoPicker.presentLibrary(from: presenter)
                },
                onPickCamera: { presenter in
                    photoPicker.presentCamera(from: presenter)
                }
            )
            .composerRow(top: 0, bottom: Self.spacing)
        }

        if let errorMessage = composer.errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
                .composerRow(top: 0, bottom: Self.spacing)
        }

        if isExpanded {
            actionBar
                .id(WallSections.bottomRowID(of: field))
                .composerRow(top: 0, bottom: Self.spacing)
        }
    }

    private var textRow: some View {
        HStack(alignment: .center, spacing: 12) {
            TextField(placeholder, text: $composer.text, axis: .vertical)
                .lineLimit(1...12)
                .focused(focus, equals: field)
                .font(.body)

            if composer.photos.isEmpty {
                photoMenu
            }
        }
        .photoGallery(photoGallery, photos: composer.photos.items.compactMap(\.galleryPhoto))
        .managesScrollKeyboard()
        .onAppear {
            isExpandedByFocus = isFocused
            showsPhotoStrip = !composer.photos.isEmpty
            connectPhotoPicker()
            focusEditorOnAppear()
        }
        .onChange(of: isFocused) { _, focused in
            withAnimation(.wallLayout) {
                isExpandedByFocus = focused
            }
        }
        .onChange(of: composer.photos.isEmpty) { _, isEmpty in
            withAnimation(.wallLayout) {
                showsPhotoStrip = !isEmpty
            }
        }
    }

    private var editingBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Text("Изменение записи")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Spacer(minLength: 8)
            Button {
                withAnimation(.wallLayout) {
                    onCancelEditing()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Отменить изменение")
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)

            if let counter {
                Text(counter)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(composer.isOverLimit ? Color.red : Color.secondary)
            }

            submitButton
        }
    }

    private var counter: String? {
        let count = composer.text.count
        guard count > WallComposer.characterLimit - 200 else { return nil }
        return "\(count)/\(WallComposer.characterLimit)"
    }

    @ViewBuilder
    private var submitButton: some View {
        let title = composer.isEditing ? "Сохранить" : "Опубликовать"
        let button = Button(action: onSubmit) {
            if composer.isPublishing {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(composer.isEditing ? "Сохраняется" : "Публикуется")
            } else {
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .disabled(!composer.canSubmit)

        if #available(iOS 26.0, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
        }
    }

    private var photoMenu: some View {
        Menu {
            Button {
                presentPicker(fromCamera: false)
            } label: {
                Label("Выбрать фото", systemImage: "photo.on.rectangle")
            }
            if PhotoAttachmentPicker.isCameraAvailable {
                Button {
                    presentPicker(fromCamera: true)
                } label: {
                    Label("Снять фото", systemImage: "camera")
                }
            }
        } label: {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(minWidth: 44, minHeight: 32)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Добавить фото")
    }

    private func focusEditorOnAppear() {
        guard composer.takeInitialFocus() else { return }
        DispatchQueue.main.async {
            focus.wrappedValue = field
        }
    }

    private func presentPicker(fromCamera: Bool) {
        guard let presenter = UserProfilePresenter.topViewController() else { return }
        if fromCamera {
            photoPicker.presentCamera(from: presenter)
        } else {
            photoPicker.selectionLimit = composer.photos.remainingSlots
            photoPicker.presentLibrary(from: presenter)
        }
    }

    private func connectPhotoPicker() {
        let composer = composer
        photoPicker.onPreparing = { count in
            withAnimation(.wallLayout) {
                composer.errorMessage = nil
                composer.photos.beginPreparing(count: count)
            }
        }
        photoPicker.onPicked = { prepared in
            withAnimation(.wallLayout) {
                composer.photos.add(prepared)
            }
        }
        photoPicker.onFailure = { message in
            withAnimation(.wallLayout) {
                composer.photos.failPreparing()
                composer.errorMessage = message
            }
        }
    }
}

private extension View {
    func composerRow(top: CGFloat, bottom: CGFloat) -> some View {
        let insets = EdgeInsets(
            top: top,
            leading: InsetGroupedMetrics.rowContentMargin,
            bottom: bottom,
            trailing: InsetGroupedMetrics.rowContentMargin
        )
        return keepsKeyboardOnTap(extendedBy: insets)
            .listRowInsets(insets)
            .listRowSeparator(.hidden)
    }
}
