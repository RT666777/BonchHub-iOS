import Combine
import SwiftUI
import UIKit

@MainActor
final class WallComposer: ObservableObject {
    static let characterLimit = 2000

    @Published var text = "" {
        didSet { TextDrafts.save(text, for: textDraftKey) }
    }
    @Published private(set) var photos: PostPhotoAttachments
    @Published private(set) var isPublishing = false
    @Published var errorMessage: String?

    let editingPostID: Int?
    private var textDraftKey: TextDrafts.Key?
    private let uploader: any PostPhotoUploading
    private let originalText: String?
    private var wantsInitialFocus: Bool
    private var photosSubscription: AnyCancellable?

    private static var composers: [String: WallComposer] = [:]

    static func composer(for ownerUserID: String) -> WallComposer {
        if let existing = composers[ownerUserID] { return existing }
        let draftKey = TextDrafts.key("wallPost.\(ownerUserID)")
        let composer = WallComposer(
            editingPostID: nil,
            text: TextDrafts.text(for: draftKey),
            photos: [],
            uploader: WallBackendFactory.make()
        )
        composer.textDraftKey = draftKey
        composers[ownerUserID] = composer
        return composer
    }

    convenience init(editing post: WallPost) {
        self.init(
            editingPostID: post.id,
            text: post.body,
            photos: post.photos,
            uploader: WallBackendFactory.make()
        )
    }

    private init(editingPostID: Int?, text: String, photos: [PostPhoto], uploader: any PostPhotoUploading) {
        self.editingPostID = editingPostID
        self.uploader = uploader
        self.text = text
        originalText = editingPostID == nil ? nil : text
        wantsInitialFocus = editingPostID != nil
        self.photos = PostPhotoAttachments(photos: photos, uploader: uploader)
        observePhotos()
    }

    var isEditing: Bool { editingPostID != nil }

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasContent: Bool {
        !trimmedText.isEmpty || !photos.isEmpty
    }

    var isOverLimit: Bool { text.count > Self.characterLimit }

    var canSubmit: Bool {
        guard !isPublishing, hasContent, !isOverLimit else { return false }
        guard isEditing else { return true }
        return trimmedText != originalText?.trimmingCharacters(in: .whitespacesAndNewlines) || photos.hasChanges
    }

    func takeInitialFocus() -> Bool {
        defer { wantsInitialFocus = false }
        return wantsInitialFocus
    }

    func discard() {
        photos.discard()
    }

    @discardableResult
    func submit(to feed: WallFeed) async -> Bool {
        guard canSubmit else { return false }
        if errorMessage != nil {
            withAnimation(.wallLayout) { errorMessage = nil }
        }
        isPublishing = true
        defer { isPublishing = false }

        let body = trimmedText
        do {
            do {
                try await send(body: body, to: feed)
            } catch WallError.photoUnavailable {
                photos.invalidateUploads()
                try await send(body: body, to: feed)
            }
            HapticManager.shared.notification(.success)
            return true
        } catch {
            guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return false }
            withAnimation(.wallLayout) {
                errorMessage = (error as? any UserFacingError)?.errorDescription ?? error.localizedDescription
            }
            return false
        }
    }

    private func send(body: String, to feed: WallFeed) async throws {
        let photoIDs = try await photos.uploadedPhotoIDs()
        if let editingPostID {
            try await feed.update(postID: editingPostID, body: body, photoIDs: photoIDs)
        } else {
            try await feed.publish(body: body, photoIDs: photoIDs)
            withAnimation(.wallLayout) {
                photos.discard()
                text = ""
                setPhotos(PostPhotoAttachments(photos: [], uploader: uploader))
            }
        }
    }

    private func setPhotos(_ attachments: PostPhotoAttachments) {
        photos = attachments
        observePhotos()
    }

    private func observePhotos() {
        photosSubscription = photos.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }
}
