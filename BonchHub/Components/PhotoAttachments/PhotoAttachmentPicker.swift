import AVFoundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@MainActor
final class PhotoAttachmentPicker: NSObject {
    var onPicked: ((PreparedPhoto) -> Void)?
    var onFailure: ((String) -> Void)?
    var onPreparing: ((Int) -> Void)?
    var selectionLimit = 1
    var allowsVideos = false
    var onPickedVideo: ((URL) -> Void)?

    private var presentedSelf: PhotoAttachmentPicker?

    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func presentLibrary(from presenter: UIViewController) {
        var configuration = PHPickerConfiguration()
        configuration.filter = allowsVideos ? .any(of: [.images, .videos]) : .images
        configuration.selectionLimit = max(1, selectionLimit)
        configuration.selection = selectionLimit > 1 ? .ordered : .default
        configuration.preferredAssetRepresentationMode = .current
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            configuration.metadataOptions = [.removeLocation]
        }
        #endif

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        picker.presentationController?.delegate = self
        presentedSelf = self
        presenter.present(picker, animated: true)
    }

    func presentCamera(from presenter: UIViewController) {
        guard Self.isCameraAvailable else { return }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showCamera(from: presenter)
        case .notDetermined:
            Task {
                guard await AVCaptureDevice.requestAccess(for: .video) else { return }
                self.showCamera(from: presenter)
            }
        case .denied, .restricted:
            presentCameraDenied(from: presenter)
        @unknown default:
            presentCameraDenied(from: presenter)
        }
    }

    private func showCamera(from presenter: UIViewController) {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = allowsVideos ? [UTType.image.identifier, UTType.movie.identifier] : [UTType.image.identifier]
        picker.cameraCaptureMode = .photo
        if allowsVideos {
            picker.videoQuality = .typeHigh
        }
        picker.delegate = self
        presentedSelf = self
        presenter.present(picker, animated: true)
    }

    private func presentCameraDenied(from presenter: UIViewController) {
        let alert = UIAlertController(
            title: "Нет доступа к камере",
            message: "Разрешите доступ к камере в Настройках, чтобы снимать фото и видео.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Настройки", style: .default) { _ in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        })
        presenter.present(alert, animated: true)
    }

    enum LoadFailure: Error {
        case notDownloaded
    }

    private static let photoNotDownloadedMessage =
        "Фото не скачалось из iCloud. Проверьте интернет и выберите его снова."
    private static let videoNotDownloadedMessage =
        "Видео не скачалось из iCloud. Проверьте интернет и выберите его снова."

    private func deliver(_ result: Result<PreparedPhoto, Error>) {
        switch result {
        case let .success(prepared):
            onPicked?(prepared)
        case .failure(LoadFailure.notDownloaded):
            onFailure?(Self.photoNotDownloadedMessage)
        case .failure:
            onFailure?("Не удалось прочитать фото. Попробуйте другое.")
        }
    }

    private func pickerDidClose() {
        presentedSelf = nil
    }
}

extension PhotoAttachmentPicker: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        pickerDidClose()
    }
}

extension PhotoAttachmentPicker: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        let providers = results.map(\.itemProvider)
        picker.dismiss(animated: true) {
            self.pickerDidClose()
            self.prepare(providers: providers)
        }
    }

    func prepare(providers: [NSItemProvider]) {
        guard !providers.isEmpty else { return }
        onPreparing?(providers.count)
        Task {
            for provider in providers {
                if allowsVideos, provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                    switch await Self.copyMovie(from: provider) {
                    case let .success(url):
                        await deliverVideo(url)
                    case .failure(LoadFailure.notDownloaded):
                        onFailure?(Self.videoNotDownloadedMessage)
                    case .failure:
                        onFailure?("Не удалось прочитать видео. Попробуйте другое.")
                    }
                    continue
                }
                guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else {
                    onFailure?("Это не фото. Выберите изображение.")
                    continue
                }
                deliver(await Self.prepare(provider: provider))
            }
        }
    }

    private func deliverVideo(_ url: URL) async {
        if let onPickedVideo {
            onPickedVideo(url)
        } else if let prepared = await PreparedPhoto.video(from: url) {
            onPicked?(prepared)
        } else {
            try? FileManager.default.removeItem(at: url)
            onFailure?("Не удалось прочитать видео. Попробуйте другое.")
        }
    }

    nonisolated private static func copyMovie(from provider: NSItemProvider) async -> Result<URL, Error> {
        await ItemProviderLoading.load(stalled: .failure(LoadFailure.notDownloaded)) { finish in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, error in
                guard let url else {
                    finish(.failure(error ?? PhotoPreparation.Failure.unreadable))
                    return
                }
                finish(Result { try copyToDrafts(url) })
            }
        }
    }

    nonisolated static func copyToDrafts(_ url: URL) throws -> URL {
        let directory = VideoPreparation.temporaryDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
        let destination = directory.appendingPathComponent("source-\(UUID().uuidString).\(ext)")
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    nonisolated private static func prepare(provider: NSItemProvider) async -> Result<PreparedPhoto, Error> {
        let notDownloaded: Result<PreparedPhoto, Error> = .failure(LoadFailure.notDownloaded)
        let fromFile = await ItemProviderLoading.load(stalled: notDownloaded) { finish in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
                guard let url else {
                    finish(.failure(error ?? PhotoPreparation.Failure.unreadable))
                    return
                }
                finish(Result { try PhotoPreparation.prepare(fileURL: url) })
            }
        }
        switch fromFile {
        case .success, .failure(LoadFailure.notDownloaded):
            return fromFile
        case .failure:
            break
        }
        return await ItemProviderLoading.load(stalled: notDownloaded) { finish in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                guard let data else {
                    finish(.failure(error ?? PhotoPreparation.Failure.unreadable))
                    return
                }
                finish(Result { try PhotoPreparation.prepare(data: data) })
            }
        }
    }
}

extension PhotoAttachmentPicker: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        if allowsVideos, let movieURL = info[.mediaURL] as? URL {
            let copied = try? Self.copyToDrafts(movieURL)
            picker.dismiss(animated: true) {
                self.pickerDidClose()
                self.onPreparing?(1)
                if let copied {
                    Task { await self.deliverVideo(copied) }
                } else {
                    self.onFailure?("Не удалось сохранить видео.")
                }
            }
            return
        }
        guard let image = info[.originalImage] as? UIImage else {
            picker.dismiss(animated: true) { self.pickerDidClose() }
            onFailure?("Не удалось получить снимок.")
            return
        }
        picker.dismiss(animated: true) {
            self.pickerDidClose()
            self.onPreparing?(1)
            Task {
                let result = await Task.detached(priority: .userInitiated) {
                    Result { try PhotoPreparation.prepare(cameraImage: image) }
                }.value
                self.deliver(result)
            }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true) { self.pickerDidClose() }
    }
}
