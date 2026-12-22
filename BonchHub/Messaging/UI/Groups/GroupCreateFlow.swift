import SwiftUI
import PhotosUI
import UIKit
import Combine

@MainActor
final class GroupCreateFlowModel: ObservableObject {
    let picker: GroupMemberPickerModel
    let clientChatId = UUID().uuidString

    @Published var title = ""
    @Published var avatar: GroupAvatarDraft?
    @Published private(set) var isCreating = false
    @Published var error: GroupCreateFailure?

    private weak var store: UserMessagingStore?
    private let onCreated: (UserMessagingRoute) -> Void

    static let titleLimit = GroupTitleRule.maxLength

    init(store: UserMessagingStore, onCreated: @escaping (UserMessagingRoute) -> Void) {
        self.store = store
        self.picker = GroupMemberPickerModel(store: store)
        self.onCreated = onCreated
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canCreate: Bool { !trimmedTitle.isEmpty && !isCreating }

    func create() {
        guard canCreate, let store else { return }
        isCreating = true
        let members = picker.selected.map(\.userId)
        Task {
            defer { isCreating = false }
            do {
                let route = try await store.createGroupChat(
                    title: trimmedTitle,
                    memberUserIds: members,
                    clientChatId: clientChatId,
                    avatarJPEG: avatar?.jpeg
                )
                onCreated(route)
            } catch where !GroupChatErrorText.isSilent(error) {
                self.error = GroupCreateFailure(
                    text: GroupChatErrorText.make(for: error, operation: .create, name: picker.name(of:)),
                    unavailableUserIds: (error as? UserMessagingMembersUnavailable)?.userIds ?? []
                )
            } catch {}
        }
    }
}

struct GroupCreateFailure: Identifiable {
    let id = UUID()
    let text: GroupChatErrorText
    let unavailableUserIds: [String]
}

struct GroupCreateFlowView: View {
    @ObservedObject private var model: GroupCreateFlowModel
    @ObservedObject private var picker: GroupMemberPickerModel
    @State private var path: [Step] = []
    let onCancel: () -> Void

    private enum Step: Hashable { case details }

    init(model: GroupCreateFlowModel, onCancel: @escaping () -> Void) {
        self.model = model
        picker = model.picker
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack(path: $path) {
            GroupMemberPickerList(model: picker)
                .navigationTitle("Новая группа")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    DismissToolbarItem(.cancel, besidePrimaryAction: true, action: onCancel)
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Далее") { path.append(.details) }
                            .fontWeight(.semibold)
                    }
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text("Новая группа").font(.headline)
                            Text(picker.selected.isEmpty ? "Выберите участников" : "Выбрано: \(picker.selected.count)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                        }
                        .animation(.snappy(duration: 0.25), value: picker.selected.count)
                    }
                }
                .navigationDestination(for: Step.self) { _ in
                    GroupCreateDetailsView(model: model, picker: picker)
                }
        }
        .interactiveDismissDisabled(model.isCreating || !picker.selected.isEmpty || !model.title.isEmpty)
    }
}

struct GroupCreateDetailsView: View {
    @ObservedObject var model: GroupCreateFlowModel
    @ObservedObject var picker: GroupMemberPickerModel
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    GroupAvatarPickerButton(
                        draft: $model.avatar,
                        currentPhoto: nil,
                        name: model.trimmedTitle.isEmpty ? "?" : model.trimmedTitle,
                        size: 72
                    )
                    TextField("Название группы", text: $model.title)
                        .font(.title3)
                        .focused($isTitleFocused)
                        .submitLabel(.done)
                        .onSubmit { model.create() }
                        .onChange(of: model.title) { _, value in
                            let clamped = GroupTitleRule.clamped(value)
                            if clamped != value { model.title = clamped }
                        }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Название и фото увидят все участники. Их можно будет сменить потом.")
            }

            Section {
                if picker.selected.isEmpty {
                    Text("Пока только вы. Участников можно добавить и после создания.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(picker.selected) { person in
                        GroupPersonRow(name: person.name, avatarURL: person.avatarURL, subtitle: person.subtitle) {
                            EmptyView()
                        }
                        .swipeActions {
                            Button("Убрать", role: .destructive) { picker.toggle(person) }
                        }
                    }
                }
            } header: {
                Text(participantsTitle)
            }
        }
        .disabled(model.isCreating)
        .navigationTitle("Новая группа")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            SaveToolbarItem(
                title: "Создать",
                isDisabled: !model.canCreate,
                isInProgress: model.isCreating,
                action: model.create
            )
        }
        .onAppear { isTitleFocused = model.title.isEmpty }
        .alert(
            model.error?.text.title ?? "",
            isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } }),
            presenting: model.error
        ) { failure in
            if !failure.unavailableUserIds.isEmpty {
                Button("Убрать из списка") { picker.deselect(userIds: failure.unavailableUserIds) }
                Button("Отмена", role: .cancel) {}
            } else {
                Button("Повторить") { model.create() }
                Button("Отмена", role: .cancel) {}
            }
        } message: { failure in
            Text(failure.text.message)
        }
    }

    private var participantsTitle: String {
        let count = picker.selected.count + 1
        return GroupPlural.participantsCount(count)
    }
}

struct GroupAvatarDraft: Equatable {
    let image: UIImage
    let jpeg: Data

    static func make(from data: Data) -> GroupAvatarDraft? {
        guard let source = UIImage(data: data) else { return nil }
        let side = min(source.size.width, source.size.height)
        guard side > 0 else { return nil }
        let target = min(side, 1024)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format)
        let scale = target / side
        let drawSize = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let image = renderer.image { _ in
            source.draw(in: CGRect(
                x: (target - drawSize.width) / 2,
                y: (target - drawSize.height) / 2,
                width: drawSize.width,
                height: drawSize.height
            ))
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return nil }
        return GroupAvatarDraft(image: image, jpeg: jpeg)
    }
}

struct GroupAvatarPickerButton: View {
    @Binding var draft: GroupAvatarDraft?
    let currentPhoto: UserMessagePhoto?
    let name: String
    let size: CGFloat

    @State private var item: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $item, matching: .images) {
            ZStack {
                if let draft {
                    Image(uiImage: draft.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                } else if let currentPhoto {
                    GroupAvatarView(photo: currentPhoto, title: name, size: size)
                } else {
                    Circle()
                        .fill(Color.accentColor.opacity(0.15))
                        .frame(width: size, height: size)
                        .overlay {
                            Image(systemName: "camera.fill")
                                .font(.system(size: size * 0.36))
                                .foregroundStyle(.tint)
                        }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(draft == nil && currentPhoto == nil ? "Выбрать фото группы" : "Сменить фото группы")
        .onChange(of: item) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let prepared = GroupAvatarDraft.make(from: data) {
                    draft = prepared
                }
                item = nil
            }
        }
    }
}

nonisolated enum GroupPlural {
    static func participantsCount(_ count: Int) -> String {
        "\(count) \(participants(count))"
    }

    static func participants(_ count: Int) -> String {
        let mod100 = count % 100
        let mod10 = count % 10
        if (11...14).contains(mod100) { return "участников" }
        switch mod10 {
        case 1: return "участник"
        case 2...4: return "участника"
        default: return "участников"
        }
    }
}

struct GroupAvatarView: View {
    let photo: UserMessagePhoto?
    let title: String
    let size: CGFloat

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image = image ?? memoryImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let placeholder = photo?.placeholder.flatMap(UIImage.init(data:)) {
                Image(uiImage: placeholder)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: size * 0.04)
            } else {
                AvatarView(url: nil, name: title, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: photo?.id) {
            image = nil
            guard let photo else { return }
            image = await ImageCacheService.shared.image(for: photo.thumbnailURL)
        }
    }

    private var memoryImage: UIImage? {
        photo.flatMap { ImageCacheService.shared.memoryImage(for: $0.thumbnailURL) }
    }
}
