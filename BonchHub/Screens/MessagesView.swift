import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct MessagesView: View {
    @AppStorage("isUniversityAccountLinked") private var isUniversityAccountLinked = false
    @AppStorage("lastUserId") private var userId = ""
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false
    @AppStorage("isAnimationsEnabled") private var isAnimationsEnabled = true
    @ObservedObject var teacherChatsStore: TeacherChatsStore
    @ObservedObject var userMessagingStore: UserMessagingStore
    @Environment(\.tabReselectPolicy) private var tabReselectPolicy
    @State private var routing = MessagesRoutingHandle()

    var body: some View {
        MessagesRootRepresentable(
            routing: routing,
            tabReselectPolicy: tabReselectPolicy,
            state: MessagesRootViewController.State(
                userId: userId,
                isUniversityAccountLinked: isUniversityAccountLinked,
                isDemoMode: isDemoMode,
                isAnimationsEnabled: isAnimationsEnabled,
                teacherChatsStore: teacherChatsStore,
                userMessagingStore: userMessagingStore
            )
        )
        .ignoresSafeArea()
        .onDeepLink { destination in
            switch destination {
            case let .messages(target):
                return routing.show(target)
            case let .chat(chatID, peerUserID, messageID):
                return routing.openChat(chatID: chatID, peerUserID: peerUserID, messageID: messageID)
            case .tabRoot, .scheduleChanges, .menu, .profile, .suggestion, .reviewComments, .wallPost, .user, .identityLink, .task, .feedPost,
                 .groupPost:
                return false
            }
        }
    }
}

@MainActor
final class MessagesRoutingHandle {
    fileprivate weak var controller: MessagesRootViewController?

    func show(_ destination: MessagesDestination) -> Bool {
        controller?.show(destination) ?? false
    }

    func openChat(chatID: Int, peerUserID: String?, messageID: Int?) -> Bool {
        controller?.openChat(chatID: chatID, peerUserID: peerUserID, messageID: messageID) ?? false
    }
}

private struct MessagesRootRepresentable: UIViewControllerRepresentable {
    let routing: MessagesRoutingHandle
    let tabReselectPolicy: TabReselectPolicy?
    let state: MessagesRootViewController.State

    func makeUIViewController(context: Context) -> UINavigationController {
        let root = MessagesRootViewController()
        routing.controller = root
        let navigationController = UINavigationController(rootViewController: root)
        navigationController.navigationBar.prefersLargeTitles = true
        root.apply(state: state)
        registerTabRoot(root: root, navigationController: navigationController)
        return navigationController
    }

    private func registerTabRoot(
        root: MessagesRootViewController,
        navigationController: UINavigationController
    ) {
        tabReselectPolicy?.register(
            TabRootActions(
                scrollView: { [weak root] in
                    root?.tabRootScrollView
                },
                popToRoot: { [weak navigationController] in
                    guard let navigationController,
                          navigationController.viewControllers.count > 1 else { return false }

                    navigationController.popToRootViewController(animated: true)
                    return true
                }
            ),
            for: .messages
        )
    }

    func updateUIViewController(_ navigationController: UINavigationController, context: Context) {
        guard let root = navigationController.viewControllers.first as? MessagesRootViewController else { return }
        routing.controller = root
        root.apply(state: state)
    }
}

struct TeacherMessageComposerView: View {
    private enum FocusedField {
        case title
        case message
    }

    let userId: String
    let lockedRecipient: TeacherMessageRecipient?
    let onSent: (SendTeacherMessageResponse) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var recipients: [TeacherMessageRecipient]
    @State private var selectedRecipientID: String
    @State private var title = ""
    @State private var messageText = ""
    @State private var attachments: [TeacherMessageDraftAttachment] = []
    @State private var isLoadingRecipients: Bool
    @State private var isSending = false
    @State private var isFileImporterPresented = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: FocusedField?

    private let messageService = SUTMessageService()

    init(
        userId: String,
        lockedRecipient: TeacherMessageRecipient? = nil,
        onSent: @escaping (SendTeacherMessageResponse) -> Void
    ) {
        self.userId = userId
        self.lockedRecipient = lockedRecipient
        self.onSent = onSent
        _recipients = State(initialValue: lockedRecipient.map { [$0] } ?? [])
        _selectedRecipientID = State(initialValue: lockedRecipient?.id ?? "")
        _isLoadingRecipients = State(initialValue: lockedRecipient == nil)
        let scope = "teacherMessage.\(lockedRecipient?.id ?? "new")"
        let titleDraftKey = TextDrafts.key(scope + ".title")
        let messageDraftKey = TextDrafts.key(scope + ".body")
        self.titleDraftKey = titleDraftKey
        self.messageDraftKey = messageDraftKey
        _title = State(initialValue: TextDrafts.text(for: titleDraftKey))
        _messageText = State(initialValue: TextDrafts.text(for: messageDraftKey))
    }

    private let titleDraftKey: TextDrafts.Key?
    private let messageDraftKey: TextDrafts.Key?

    private var canSend: Bool {
        !selectedRecipientID.isEmpty &&
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (
            !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !attachments.isEmpty
        ) &&
        !isSending &&
        !isLoadingRecipients
    }

    private var selectedRecipientName: String {
        recipients.first(where: { $0.id == selectedRecipientID })?.name ?? "Выберите получателя"
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section("Кому") {
                    if let lockedRecipient {
                        Text(lockedRecipient.name)
                    } else if isLoadingRecipients {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Загружаем список преподавателей...")
                                .foregroundStyle(.secondary)
                        }
                        .frame(height: 22)
                    } else if recipients.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Личный кабинет не вернул доступных преподавателей.")
                                .foregroundStyle(.secondary)

                            Button("Повторить") {
                                Task {
                                    await loadRecipients()
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 0) {
                            Picker("", selection: $selectedRecipientID) {
                                Text("Выберите получателя").tag("")
                                ForEach(recipients) { recipient in
                                    Text(recipient.name).tag(recipient.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .tint(selectedRecipientID.isEmpty ? .secondary : .primary)

                            Spacer(minLength: 0)
                        }
                        .frame(height: 22)
                    }
                }

                Section("Сообщение") {
                    TextField("Тема", text: $title)
                        .focused($focusedField, equals: .title)

                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $messageText)
                            .frame(minHeight: 160)
                            .padding(.leading, -4)
                            .focused($focusedField, equals: .message)

                        if messageText.isEmpty {
                            Text("Текст сообщения")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 1)
                                .allowsHitTesting(false)
                        }
                    }
                }

                Section("Вложения") {
                    Button {
                        focusedField = nil
                        isFileImporterPresented = true
                    } label: {
                        Label("Добавить файлы", systemImage: "paperclip")
                    }

                    if attachments.isEmpty {
                        Text("Можно прикрепить документы и изображения до 5 МБ каждый.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(attachments) { attachment in
                            HStack(spacing: 12) {
                                Image(systemName: attachment.iconName)
                                    .foregroundStyle(Color.accentColor)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(attachment.fileName)
                                        .font(.subheadline)
                                        .lineLimit(2)

                                    Text(attachment.sizeText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button(role: .destructive) {
                                    removeAttachment(attachment)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Преподавателю")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: title) { _, newValue in
                TextDrafts.save(newValue, for: titleDraftKey)
            }
            .onChange(of: messageText) { _, newValue in
                TextDrafts.save(newValue, for: messageDraftKey)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(
                WindowKeyboardDismissGestureView {
                    focusedField = nil
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil,
                        from: nil,
                        for: nil
                    )
                }
            )
            .toolbar {
                DismissToolbarItem(.close, besidePrimaryAction: true) {
                    dismiss()
                }

                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        if #available(iOS 26.0, *) {
                            Button {
                                Task {
                                    await sendMessage()
                                }
                            } label: {
                                Image(systemName: "arrow.up")
                            }
                            .foregroundStyle(canSend ? Color.accentColor : .gray)
                            .disabled(!canSend)
                            .buttonStyle(.glassProminent)
                        } else {
                            Button("Отправить") {
                                Task {
                                    await sendMessage()
                                }
                            }
                            .disabled(!canSend)
                        }
                    }
                }
            }
        }
        .task {
            guard recipients.isEmpty else { return }
            await loadRecipients()
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: TeacherMessageDraftAttachment.allowedContentTypes,
            allowsMultipleSelection: true
        ) { result in
            handleFileImport(result)
        }
    }

    @MainActor
    private func loadRecipients() async {
        guard !userId.isEmpty else {
            isLoadingRecipients = false
            errorMessage = "Не найден user_id для отправки сообщения."
            return
        }

        isLoadingRecipients = true
        errorMessage = nil

        do {
            let loadedRecipients = try await messageService.fetchTeacherMessageRecipients(userId: userId)
            recipients = loadedRecipients.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

            if !recipients.contains(where: { $0.id == selectedRecipientID }) {
                selectedRecipientID = recipients.first?.id ?? ""
            }
        } catch {
            errorMessage = teacherMessageErrorText(from: error)
        }

        isLoadingRecipients = false
    }

    @MainActor
    private func sendMessage() async {
        guard canSend else { return }

        focusedField = nil
        isSending = true
        errorMessage = nil

        do {
            let response = try await messageService.sendTeacherMessage(
                userId: userId,
                recipientID: selectedRecipientID,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                messageText: messageText.trimmingCharacters(in: .whitespacesAndNewlines),
                files: attachments.map(\.uploadFile)
            )
            TextDrafts.clear(titleDraftKey)
            TextDrafts.clear(messageDraftKey)
            onSent(response)
            dismiss()
        } catch {
            errorMessage = teacherMessageErrorText(from: error)
        }

        isSending = false
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var importedAttachments: [TeacherMessageDraftAttachment] = []

            for url in urls {
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess {
                        url.stopAccessingSecurityScopedResource()
                    }
                }

                do {
                    let data = try Data(contentsOf: url)
                    importedAttachments.append(
                        TeacherMessageDraftAttachment(
                            fileName: url.lastPathComponent,
                            mimeType: Self.mimeType(for: url),
                            data: data
                        )
                    )
                } catch {
                    errorMessage = "Не удалось прочитать файл \(url.lastPathComponent)."
                }
            }

            attachments.append(contentsOf: importedAttachments)

        case .failure(let error):
            errorMessage = "Не удалось выбрать файлы: \(error.localizedDescription)"
        }
    }

    private func removeAttachment(_ attachment: TeacherMessageDraftAttachment) {
        attachments.removeAll { $0.id == attachment.id }
    }

    private func teacherMessageErrorText(from error: Error) -> String {
        if let apiError = error as? APIClientError {
            return apiError.errorDescription ?? "Ошибка сервера."
        }

        return error.localizedDescription
    }

    private static func mimeType(for url: URL) -> String {
        let fileExtension = url.pathExtension.lowercased()
        return UTType(filenameExtension: fileExtension)?.preferredMIMEType ?? "application/octet-stream"
    }
}

private final class WindowKeyboardDismissGestureCoordinator: NSObject, UIGestureRecognizerDelegate {
    var action: () -> Void
    weak var installedWindow: UIWindow?

    private lazy var recognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        return recognizer
    }()

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func installIfNeeded(from view: UIView) {
        guard let window = view.window else {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                self.installIfNeeded(from: view)
            }
            return
        }

        guard installedWindow !== window else { return }
        uninstall()
        window.addGestureRecognizer(recognizer)
        installedWindow = window
    }

    func uninstall() {
        installedWindow?.removeGestureRecognizer(recognizer)
        installedWindow = nil
    }

    @objc
    private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let window = installedWindow else { return }

        let location = recognizer.location(in: window)
        let hitView = window.hitTest(location, with: nil)

        guard !Self.isTextInputView(hitView) else { return }
        action()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    private static func isTextInputView(_ view: UIView?) -> Bool {
        var current = view

        while let currentView = current {
            if currentView is UITextField || currentView is UITextView {
                return true
            }
            current = currentView.superview
        }

        return false
    }
}

private struct WindowKeyboardDismissGestureView: UIViewRepresentable {
    let action: () -> Void

    typealias Coordinator = WindowKeyboardDismissGestureCoordinator

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isHidden = true
        DispatchQueue.main.async {
            context.coordinator.installIfNeeded(from: view)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.action = action
        DispatchQueue.main.async {
            context.coordinator.installIfNeeded(from: uiView)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }
}

private struct TeacherMessageDraftAttachment: Identifiable, Hashable {
    let id = UUID()
    let fileName: String
    let mimeType: String
    let data: Data

    var uploadFile: TeacherMessageUploadFile {
        TeacherMessageUploadFile(
            fileName: fileName,
            mimeType: mimeType,
            data: data
        )
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
    }

    var iconName: String {
        switch fileName.lowercased().split(separator: ".").last {
        case "jpg", "jpeg", "png":
            return "photo"
        case "pdf":
            return "doc.richtext"
        case "doc", "docx", "rtf":
            return "doc.text"
        case "xls", "xlsx":
            return "tablecells"
        case "txt":
            return "text.alignleft"
        default:
            return "doc"
        }
    }

    static var allowedContentTypes: [UTType] {
        [
            .pdf,
            .png,
            .jpeg,
            .plainText,
            .rtf,
            UTType(filenameExtension: "jpg") ?? .image,
            UTType(filenameExtension: "doc") ?? .data,
            UTType(filenameExtension: "docx") ?? .data,
            UTType(filenameExtension: "xls") ?? .data,
            UTType(filenameExtension: "xlsx") ?? .data
        ]
    }
}
