import SwiftUI
import Combine

@MainActor
final class AttestationViewModel: ObservableObject {
    enum FetchTrigger {
        case initial
        case backgroundValidation
        case pullToRefresh

        var shouldShowBlockingLoader: Bool {
            self == .initial
        }

        var shouldSurfaceErrors: Bool {
            self != .backgroundValidation
        }
    }

    @Published var terms: [AttestationTerm] = []
    @Published var attestations: [AttestationSection] = []
    @Published var selectedSemester: String = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isCached = false
    @Published var updatedAt: Date?

    private let userId: String
    private let service = AttestationService()
    private let updates = LKUpdatesStore.shared
    private var updatesCancellable: AnyCancellable?
    var isSyncingSelection = false
    private let cacheNamespace = DemoModeStore.cacheNamespace
    private var cacheKey: String { "attestation_cache_\(cacheNamespace)_\(userId)" }

    private var isShowingDefaultSemester = true

    private var serverDefaultSemester: String?

    private struct CachedAttestationPayload: Codable {
        let selectedSemester: String
        let response: AttestationResponse
        let isDefaultSemester: Bool?
    }

    init(userId: String) {
        self.userId = userId
        self.selectedSemester = Self.defaultSemesterValue()
        loadFromCache()
        observeUpdates()
    }

    private func observeUpdates() {
        updatesCancellable = updates.changes
            .filter { $0 == .attestations }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isShowingDefaultSemester else { return }
                    await self.load(for: nil, trigger: .backgroundValidation)
                }
            }
    }

    func loadInitialData() async {
        if terms.isEmpty && attestations.isEmpty {
            await load(for: nil, trigger: .initial)
            return
        }

        if await updates.shouldReload(.attestations) {
            await load(for: nil, trigger: .backgroundValidation)
        }
    }

    func requestSemester(for semester: String) -> String? {
        let normalized = semester.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty { return nil }
        return normalized == serverDefaultSemester ? nil : normalized
    }

    func load(for semester: String?, trigger: FetchTrigger = .backgroundValidation) async {
        guard !userId.isEmpty else {
            errorMessage = "Не найден user_id для загрузки аттестации."
            return
        }

        let normalizedSemester = semester?.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestedSemester = (normalizedSemester?.isEmpty ?? true) ? nil : normalizedSemester

        if trigger.shouldShowBlockingLoader && attestations.isEmpty {
            isLoading = true
        }

        if trigger.shouldSurfaceErrors {
            errorMessage = nil
        }

        defer {
            isLoading = false
        }

        do {
            let response: AttestationResponse
            if requestedSemester == nil {
                response = try await updates.track(.attestations) {
                    try await service.fetchAttestations(userId: userId, semester: nil)
                }
            } else {
                response = try await service.fetchAttestations(userId: userId, semester: requestedSemester)
            }

            isShowingDefaultSemester = requestedSemester == nil
            applyResponse(response, requestedSemester: requestedSemester ?? selectedSemester)
            if isShowingDefaultSemester {
                serverDefaultSemester = selectedSemester
                saveToCache(response: response, selectedSemester: selectedSemester)
            }
        } catch {
            if trigger.shouldSurfaceErrors && attestations.isEmpty {
                errorMessage = "Не удалось загрузить аттестацию: \(error.localizedDescription)"
            }
        }
    }

    private static func defaultSemesterValue(now: Date = Date(), calendar: Calendar = .current) -> String {
        let year = calendar.component(.year, from: now)
        let month = calendar.component(.month, from: now)

        let startYear = month >= 9 ? year : year - 1
        let endYear = startYear + 1
        let attestationIndex = month >= 2 && month <= 6 ? 0 : 1

        return "\(startYear)/\(endYear)_\(attestationIndex)"
    }

    private func applyResponse(_ response: AttestationResponse, requestedSemester: String) {
        terms = response.terms
        attestations = response.attestations
        isCached = response.is_cached ?? false
        updatedAt = Self.parseDate(response.updated_at)

        isSyncingSelection = true
        if let selectedTerm = response.terms.first(where: \.is_selected) {
            selectedSemester = selectedTerm.value
        } else if response.terms.contains(where: { $0.value == requestedSemester }) {
            selectedSemester = requestedSemester
        } else if let firstTerm = response.terms.first {
            selectedSemester = firstTerm.value
        } else {
            selectedSemester = requestedSemester
        }
        isSyncingSelection = false
    }

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: raw) { return date }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fallback.date(from: raw)
    }

    private func loadFromCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let payload = try? JSONDecoder().decode(CachedAttestationPayload.self, from: data),
              payload.isDefaultSemester ?? true else {
            return
        }

        applyResponse(payload.response, requestedSemester: payload.selectedSemester)
        serverDefaultSemester = selectedSemester
    }

    private func saveToCache(response: AttestationResponse, selectedSemester: String) {
        let payload = CachedAttestationPayload(
            selectedSemester: selectedSemester,
            response: response,
            isDefaultSemester: true
        )

        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}

struct AttestationView: View {
    @StateObject private var viewModel: AttestationViewModel

    init(userId: String) {
        _viewModel = StateObject(wrappedValue: AttestationViewModel(userId: userId))
    }

    var body: some View {
        List {
            if !viewModel.terms.isEmpty {
                Section("Период") {
                    Picker("Аттестация", selection: $viewModel.selectedSemester) {
                        ForEach(viewModel.terms) { term in
                            Text(term.label).tag(term.value)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            if let errorMessage = viewModel.errorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(errorMessage)
                            .foregroundStyle(.red)

                        Button("Повторить") {
                            Task {
                                await viewModel.load(
                                    for: viewModel.requestSemester(for: viewModel.selectedSemester),
                                    trigger: .initial
                                )
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if viewModel.attestations.isEmpty && !viewModel.isLoading && viewModel.errorMessage == nil {
                Section {
                    ContentUnavailableView(
                        "Нет данных по аттестации",
                        systemImage: "checklist.unchecked",
                        description: Text("Попробуйте выбрать другой период.")
                    )
                }
            } else {
                ForEach(viewModel.attestations) { section in
                    Section(section.title) {
                        ForEach(section.entries) { entry in
                            AttestationEntryRow(entry: entry)
                        }
                    }
                }
            }

            if let footer = freshnessText {
                Section {
                    Text(footer)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .winterListBackground()
        .overlay {
            if viewModel.isLoading && viewModel.attestations.isEmpty {
                ProgressView("Загрузка аттестации...")
            }
        }
        .navigationTitle("Аттестация")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await viewModel.loadInitialData()
        }
        .onChange(of: viewModel.selectedSemester) { oldValue, newValue in
            guard !viewModel.isSyncingSelection else { return }
            guard !newValue.isEmpty, newValue != oldValue else { return }
            Task {
                await viewModel.load(
                    for: viewModel.requestSemester(for: newValue),
                    trigger: .backgroundValidation
                )
            }
        }
        .refreshable {
            await viewModel.load(
                for: viewModel.requestSemester(for: viewModel.selectedSemester),
                trigger: .pullToRefresh
            )
        }
    }

    private var freshnessText: String? {
        guard let updatedAt = viewModel.updatedAt else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM, HH:mm"
        let prefix = viewModel.isCached ? "Данные из кэша" : "Обновлено"
        return "\(prefix): \(formatter.string(from: updatedAt))"
    }
}

private struct AttestationEntryRow: View {
    let entry: AttestationEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(entry.index)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.discipline)
                        .font(.headline)

                    Text(entry.grade)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(gradeColor)

                    if !entry.reason.isEmpty {
                        Text(entry.reason)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if !entry.teacher.isEmpty {
                        Text(entry.teacher)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var gradeColor: Color {
        let normalized = entry.grade.lowercased()
        if normalized.contains("не") || normalized.contains("задолж") {
            return .red
        }
        if normalized.contains("аттест") || normalized.contains("зач") {
            return .green
        }
        return .primary
    }
}
