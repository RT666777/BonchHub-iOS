import Combine
import QuickLook
import SwiftUI
import UIKit

nonisolated struct PreviewedGroupFile: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let localURL: URL
}

@MainActor
final class GroupFilePreviewStore: ObservableObject {
    @Published private(set) var loadingItemID: GroupFileItem.ID?
    @Published var previewedFile: PreviewedGroupFile?
    @Published var errorMessage: String?

    private var task: Task<Void, Never>?

    func isLoading(_ item: GroupFileItem) -> Bool {
        loadingItemID == item.id
    }

    func open(_ item: GroupFileItem) {
        guard let url = item.url else {
            errorMessage = "У этого вложения нет рабочей ссылки."
            return
        }
        open(url, fileName: item.title, rowID: item.id)
    }

    func open(_ url: URL, fileName: String, rowID: GroupFileItem.ID) {
        if loadingItemID == rowID {
            cancel()
            return
        }

        task?.cancel()
        loadingItemID = rowID

        let request = APIClient.shared.prepareRequest(url: url, method: "GET")
        let itemID = rowID

        task = Task { [weak self] in
            let outcome: GroupFileDownload.Outcome
            do {
                outcome = try await GroupFileDownload.perform(request: request, fileName: fileName, remoteURL: url)
            } catch {
                guard let self, !error.isCancellation else { return }
                self.loadingItemID = nil
                self.errorMessage = "Не удалось открыть файл. Проверьте подключение и попробуйте снова."
                return
            }

            guard let self, !Task.isCancelled else { return }
            self.loadingItemID = nil

            switch outcome {
            case .preview(let localURL):
                self.previewedFile = PreviewedGroupFile(id: itemID, title: fileName, localURL: localURL)
                HapticManager.shared.impact(.light)
            case .openExternally(let remoteURL):
                await UIApplication.shared.open(remoteURL)
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        loadingItemID = nil
    }
}

nonisolated enum GroupFileDownload {
    enum Outcome: Sendable {
        case preview(URL)
        case openExternally(URL)
    }

    enum Failure: LocalizedError {
        case badStatus(Int)

        var errorDescription: String? {
            switch self {
            case .badStatus(let code): return "Сервер ответил кодом \(code)."
            }
        }
    }

    static func perform(request: URLRequest, fileName: String, remoteURL: URL) async throws -> Outcome {
        let (temporaryURL, response) = try await URLSession.shared.download(for: request)

        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw Failure.badStatus(http.statusCode)
        }

        let safeName = sanitized(fileName: fileName, response: response)

        if isHTMLPage(response: response, fileName: safeName) {
            try? FileManager.default.removeItem(at: temporaryURL)
            return .openExternally(remoteURL)
        }

        return .preview(try store(temporaryURL, as: safeName))
    }

    private static func isHTMLPage(response: URLResponse, fileName: String) -> Bool {
        guard let mimeType = response.mimeType?.lowercased(), mimeType.contains("html") else { return false }
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        return fileExtension != "html" && fileExtension != "htm"
    }

    private static func sanitized(fileName: String, response: URLResponse) -> String {
        let fallback = response.suggestedFilename ?? "Файл"
        let source = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = source.isEmpty ? fallback : source

        let cleaned = candidate
            .components(separatedBy: CharacterSet(charactersIn: "/\\:\0"))
            .joined(separator: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))

        return cleaned.isEmpty ? "Файл" : cleaned
    }

    private static func store(_ temporaryURL: URL, as fileName: String) throws -> URL {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("GroupFiles", isDirectory: true)
        try? fileManager.removeItem(at: root)

        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let destination = directory.appendingPathComponent(fileName)
        try fileManager.moveItem(at: temporaryURL, to: destination)
        return destination
    }
}

struct QuickLookPreview: UIViewControllerRepresentable {
    let file: PreviewedGroupFile
    let onDismiss: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(
            rootViewController: GroupFilePreviewContainerController(file: file, onDismiss: onDismiss)
        )
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {
        let container = controller.viewControllers.first as? GroupFilePreviewContainerController
        container?.apply(file: file, onDismiss: onDismiss)
    }
}

private final class GroupFilePreviewContainerController: UIViewController, QLPreviewControllerDataSource {
    private var file: PreviewedGroupFile
    private var onDismiss: () -> Void
    private let preview = QLPreviewController()

    init(file: PreviewedGroupFile, onDismiss: @escaping () -> Void) {
        self.file = file
        self.onDismiss = onDismiss
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(file: PreviewedGroupFile, onDismiss: @escaping () -> Void) {
        self.file = file
        self.onDismiss = onDismiss

        guard isViewLoaded else { return }
        applyFile()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemBackground

        preview.dataSource = self
        addChild(preview)
        preview.view.frame = view.bounds
        preview.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(preview.view)
        preview.didMove(toParent: self)

        installBarButtons()
        applyFile()
    }

    private func applyFile() {
        title = file.title
        preview.reloadData()
    }

    private func installBarButtons() {
        let shareItem = UIBarButtonItem(
            systemItem: .action,
            primaryAction: UIAction { [weak self] _ in self?.presentShareSheet() },
            menu: nil
        )
        shareItem.accessibilityLabel = "Поделиться"

        navigationItem.leftBarButtonItem = shareItem
        navigationItem.rightBarButtonItem = .dismissItem(.close) { [weak self] in
            self?.onDismiss()
        }
    }

    private func presentShareSheet() {
        let controller = UIActivityViewController(activityItems: [file.localURL], applicationActivities: nil)
        controller.popoverPresentationController?.barButtonItem = navigationItem.leftBarButtonItem
        present(controller, animated: true)
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        file.localURL as NSURL
    }
}
