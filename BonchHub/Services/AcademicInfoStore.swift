import Combine
import Foundation
import UIKit

@MainActor
final class AcademicInfoStore: ObservableObject {
    static let shared = AcademicInfoStore()

    @Published private(set) var info: AcademicInfo?
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String?
    @Published private(set) var visibilityError: String?

    private var confirmed: AcademicInfo?
    private var isSavingVisibility = false

    private let service = AcademicInfoService()
    private let refreshInterval: TimeInterval = 120
    private var lastFetchAt: Date?
    private var inFlightLoad: Task<Void, Never>?

    private let cacheKeyPrefix = "academicInfo.cache."
    private var cachedUserId: String?

    private init() {
        loadFromCache()
    }

    func revalidateIfNeeded() async {
        adoptCurrentUserIfChanged()
        if let lastFetchAt, Date().timeIntervalSince(lastFetchAt) < refreshInterval {
            return
        }
        await reload()
    }

    func reload() async {
        adoptCurrentUserIfChanged()
        if let inFlightLoad {
            await inFlightLoad.value
            return
        }

        let task = Task { await self.fetch() }
        inFlightLoad = task
        await task.value
        if inFlightLoad == task {
            inFlightLoad = nil
        }
    }

    func reset() {
        inFlightLoad?.cancel()
        inFlightLoad = nil
        info = nil
        confirmed = nil
        loadError = nil
        visibilityError = nil
        lastFetchAt = nil
        clearCache(for: cachedUserId)
        cachedUserId = nil
    }

    private func fetch() async {
        guard APIClient.shared.hasAuthenticatedSession || DemoModeStore.isEnabled else {
            reset()
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let fresh = try await service.fetch()
            lastFetchAt = Date()
            loadError = nil
            confirmed = fresh
            if isSavingVisibility, var shown = info {
                shown.values = fresh.values
                shown.syncedAt = fresh.syncedAt
                info = shown
            } else {
                info = fresh
            }
            persistCache()
        } catch where !error.isCancellation {
            loadError = (error as? LocalizedError)?.errorDescription
                ?? "Не удалось загрузить сведения. Проверьте подключение."
        } catch {}
    }

    func setVisible(_ isVisible: Bool, for field: AcademicField) {
        guard var shown = info, shown.values[field] != nil else { return }
        guard shown.visibleFields.contains(field) != isVisible else { return }

        if isVisible {
            shown.visibleFields.insert(field)
        } else {
            shown.visibleFields.remove(field)
        }
        info = shown
        visibilityError = nil

        guard !isSavingVisibility else { return }
        Task { await saveVisibility() }
    }

    private func saveVisibility() async {
        isSavingVisibility = true
        defer { isSavingVisibility = false }

        while let target = info?.visibleFields, target != confirmed?.visibleFields {
            do {
                let accepted = try await service.setVisibleFields(target)
                confirmed = accepted
                if var shown = info, shown.visibleFields != target {
                    shown.values = accepted.values
                    shown.syncedAt = accepted.syncedAt
                    info = shown
                } else {
                    info = accepted
                }
            } catch where !error.isCancellation {
                info = confirmed
                HapticManager.shared.notification(.error)
                visibilityError = (error as? LocalizedError)?.errorDescription
                    ?? "Не удалось сохранить. Проверьте подключение."
                break
            } catch {
                info = confirmed
                break
            }
        }
        persistCache()
    }

    private func cacheKey(for userId: String) -> String {
        cacheKeyPrefix + userId
    }

    private func adoptCurrentUserIfChanged() {
        guard cachedUserId != APIClient.shared.authenticatedUserId else { return }
        loadFromCache()
    }

    private func loadFromCache() {
        lastFetchAt = nil
        loadError = nil
        visibilityError = nil

        guard let userId = APIClient.shared.authenticatedUserId, !userId.isEmpty else {
            cachedUserId = nil
            info = nil
            confirmed = nil
            return
        }

        cachedUserId = userId
        let cached = UserDefaults.standard.data(forKey: cacheKey(for: userId))
            .flatMap { try? JSONDecoder().decode(AcademicInfoDTO.self, from: $0) }?
            .info
        info = cached
        confirmed = cached
    }

    private func persistCache() {
        guard let userId = cachedUserId, !userId.isEmpty, let confirmed else { return }
        guard let data = try? JSONEncoder().encode(AcademicInfoDTO(confirmed)) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey(for: userId))
    }

    private func clearCache(for userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: cacheKey(for: userId))
    }
}
