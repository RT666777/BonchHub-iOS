import SwiftUI

struct WallSettingsSection: View {
    @State private var settings: WallSettings?
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let backend: any WallBackend = WallBackendFactory.make()

    var body: some View {
        Section {
            if let settings {
                Picker(selection: binding(\.whoCanPost, current: settings)) {
                    Text("Все").tag(WallAudience.everyone)
                    Text("Собеседники").tag(WallAudience.contacts)
                    Text("Только я").tag(WallAudience.owner)
                } label: {
                    HStack(spacing: 12) {
                        TGIconBox(icon: "square.and.pencil", color: .orange)
                        Text("Кто может писать")
                    }
                }
                .deepLinkHighlightedRow(.privacyWallPosting)
                Picker(selection: binding(\.whoCanComment, current: settings)) {
                    Text("Все").tag(WallAudience.everyone)
                    Text("Собеседники").tag(WallAudience.contacts)
                    Text("Никто").tag(WallAudience.nobody)
                } label: {
                    HStack(spacing: 12) {
                        TGIconBox(icon: "bubble.left.and.bubble.right.fill", color: .teal)
                        Text("Кто может комментировать")
                    }
                }
                .deepLinkHighlightedRow(.privacyWallComments)
            } else if let errorMessage {
                Button("Повторить") { Task { await load() } }
                    .accessibilityHint(errorMessage)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        } header: {
            Text("Стена")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Собеседники — те, с кем у вас есть переписка. Вы сами пишете и отвечаете на своей стене всегда.")
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
        }
        .pickerStyle(.menu)
        .disabled(isSaving)
        .task {
            guard settings == nil else { return }
            await load()
        }
    }

    private func binding(_ keyPath: WritableKeyPath<WallSettings, WallAudience>, current: WallSettings) -> Binding<WallAudience> {
        Binding(
            get: { settings?[keyPath: keyPath] ?? current[keyPath: keyPath] },
            set: { newValue in
                guard var updated = settings, updated[keyPath: keyPath] != newValue else { return }
                updated[keyPath: keyPath] = newValue
                save(updated)
            }
        )
    }

    private func load() async {
        errorMessage = nil
        do {
            settings = try await backend.settings()
        } catch where !error.isCancellation {
            errorMessage = (error as? any UserFacingError)?.errorDescription ?? "Не удалось загрузить настройки стены."
        } catch {}
    }

    private func save(_ updated: WallSettings) {
        let previous = settings
        settings = updated
        errorMessage = nil
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                settings = try await backend.updateSettings(updated)
            } catch where !error.isCancellation {
                settings = previous
                HapticManager.shared.notification(.error)
                errorMessage = (error as? any UserFacingError)?.errorDescription ?? "Не удалось сохранить. Проверьте подключение."
            } catch {}
        }
    }
}
