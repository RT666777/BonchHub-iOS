import UIKit

extension UserMessagingPhotoOutbox {
    nonisolated static func store(_ prepared: PreparedPhoto, userId: String) throws -> String {
        guard let previewData = prepared.displayImage.jpegData(compressionQuality: 0.85) else {
            throw PhotoPreparation.Failure.unreadable
        }
        let fileName = makeFileName(userId: userId)
        try write(uploadData: prepared.uploadData, previewData: previewData, as: fileName)
        return fileName
    }
}
