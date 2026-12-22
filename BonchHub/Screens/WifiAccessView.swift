import SwiftUI
import Combine
import CryptoKit

@MainActor
final class WifiAccessViewModel: ObservableObject {
    enum FetchTrigger {
        case initial
        case backgroundValidation
        case pullToRefresh

        var shouldShowBlockingLoader: Bool { self == .initial }
        var shouldSurfaceErrors: Bool { self != .backgroundValidation }
    }

    enum JoinPresentation: Equatable {
        case available(error: String?)
        case joining
        case saved
        case keyChanged(error: String?)
        case alreadyConnected
    }

    enum PasswordRequestState: Equatable {
        case idle
        case sending
        case sent(at: Date)
        case failed(String)
    }

    static let passwordRequestCooldown: TimeInterval = 60

    private enum JoinAttempt: Equatable {
        case joining
        case alreadyConnected
        case failed(String)
    }

    @Published private(set) var networks: [WifiNetwork] = []
    @Published private(set) var serviceLogin: String?
    @Published private(set) var updatedAt: Date?
    @Published private(set) var isCached = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    @Published private(set) var savedSSIDs: Set<String> = []
    @Published private var joinAttempts: [String: JoinAttempt] = [:]
    private var savedKeyDigests: [String: String] = [:]

    @Published private(set) var passwordRequest: PasswordRequestState = .idle

    private let userId: String
    private let service = ServiceAccessService()
    private let updates = LKUpdatesStore.shared
    private var updatesCancellable: AnyCancellable?
    private var cacheKey: String { "service_access_cache_\(DemoModeStore.cacheNamespace)_\(userId)" }
    private var savedKeysKey: String { "wifi_saved_key_digests_\(DemoModeStore.cacheNamespace)" }
    private var passwordRequestKey: String { "wifi_password_requested_at_\(DemoModeStore.cacheNamespace)_\(userId)" }

    init(userId: String) {
        self.userId = userId
        savedKeyDigests = UserDefaults.standard.dictionary(forKey: savedKeysKey) as? [String: String] ?? [:]
        loadFromCache()
        restorePasswordRequest()
        observeUpdates()
    }

    private func observeUpdates() {
        updatesCancellable = updates.changes
            .filter { $0 == .serviceAccess }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.load(trigger: .backgroundValidation)
                }
            }
    }

    func loadInitialData() async {
        if hasLoadedOnce {
            if await updates.shouldReload(.serviceAccess) {
                await load(trigger: .backgroundValidation)
            }
        } else {
            await load(trigger: .initial)
        }
    }

    func load(trigger: FetchTrigger = .backgroundValidation) async {
        guard !userId.isEmpty else {
            errorMessage = "Не найден user_id для загрузки доступов."
            return
        }

        if trigger.shouldShowBlockingLoader && !hasLoadedOnce {
            isLoading = true
        }
        if trigger.shouldSurfaceErrors {
            errorMessage = nil
        }
        defer { isLoading = false }

        do {
            let response = try await updates.track(.serviceAccess) {
                try await service.fetchServiceAccess(userId: userId)
            }
            apply(response)
            saveToCache(response)
        } catch {
            guard !error.isCancellation else { return }
            if trigger.shouldSurfaceErrors && !hasLoadedOnce {
                errorMessage = "Не удалось загрузить доступы: \(error.localizedDescription)"
            }
        }
    }

    func refreshSavedNetworks() async {
        savedSSIDs = await WifiNetworkJoiner.savedSSIDs()
    }

    func join(_ network: WifiNetwork) async {
        guard joinAttempts[network.ssid] != .joining,
              case let .sharedKey(key) = network.authentication else { return }
        joinAttempts[network.ssid] = .joining

        do {
            switch try await WifiNetworkJoiner.join(network) {
            case .saved:
                savedSSIDs.insert(network.ssid)
                rememberSavedKey(key, for: network.ssid)
                joinAttempts[network.ssid] = nil
                HapticManager.shared.notification(.success)
            case .alreadyConnected:
                joinAttempts[network.ssid] = .alreadyConnected
            case .declined:
                joinAttempts[network.ssid] = nil
            }
        } catch {
            joinAttempts[network.ssid] = .failed(error.localizedDescription)
            HapticManager.shared.notification(.error)
        }
    }

    func joinPresentation(for network: WifiNetwork) -> JoinPresentation {
        let attempt = joinAttempts[network.ssid]
        if attempt == .joining { return .joining }

        let error: String? = if case let .failed(message) = attempt { message } else { nil }

        guard savedSSIDs.contains(network.ssid) else {
            return attempt == .alreadyConnected ? .alreadyConnected : .available(error: error)
        }
        if case let .sharedKey(key) = network.authentication,
           let digest = savedKeyDigests[network.ssid],
           digest != Self.digest(of: key) {
            return .keyChanged(error: error)
        }
        return .saved
    }

    private func rememberSavedKey(_ key: String, for ssid: String) {
        savedKeyDigests[ssid] = Self.digest(of: key)
        UserDefaults.standard.set(savedKeyDigests, forKey: savedKeysKey)
    }

    private static func digest(of key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var canRequestPassword: Bool {
        guard serviceLogin != nil else { return false }
        return networks.contains { network in
            if case .personalLogin = network.authentication { return true }
            return false
        }
    }

    func requestPassword() async {
        guard let serviceLogin, passwordRequest != .sending else { return }
        if case let .sent(at) = passwordRequest,
           Date().timeIntervalSince(at) < Self.passwordRequestCooldown {
            return
        }

        passwordRequest = .sending
        do {
            try await ServicePasswordRecoveryClient.requestPassword(serviceLogin: serviceLogin)
            let now = Date()
            passwordRequest = .sent(at: now)
            UserDefaults.standard.set(now, forKey: passwordRequestKey)
            HapticManager.shared.notification(.success)
        } catch {
            guard !error.isCancellation else {
                passwordRequest = .idle
                return
            }
            passwordRequest = .failed(error.localizedDescription)
            HapticManager.shared.notification(.error)
        }
    }

    private func restorePasswordRequest() {
        guard let sentAt = UserDefaults.standard.object(forKey: passwordRequestKey) as? Date,
              Date().timeIntervalSince(sentAt) < Self.passwordRequestCooldown else { return }
        passwordRequest = .sent(at: sentAt)
    }

    private func apply(_ response: ServiceAccessResponse) {
        networks = response.wifiNetworks
        serviceLogin = response.serviceLogin
        updatedAt = response.updatedDate
        isCached = response.isCached
        hasLoadedOnce = true
    }

    private func loadFromCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let response = try? JSONDecoder().decode(ServiceAccessResponse.self, from: data) else {
            return
        }
        apply(response)
    }

    private func saveToCache(_ response: ServiceAccessResponse) {
        if let data = try? JSONEncoder().encode(response) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}

struct WifiAccessView: View {
    @StateObject private var viewModel: WifiAccessViewModel
    @Environment(\.scenePhase) private var scenePhase

    init(userId: String) {
        _viewModel = StateObject(wrappedValue: WifiAccessViewModel(userId: userId))
    }

    var body: some View {
        List {
            if let errorMessage = viewModel.errorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                        Button("Повторить") {
                            Task { await viewModel.load(trigger: .initial) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if viewModel.hasLoadedOnce {
                content
            }
        }
        .winterListBackground()
        .listStyle(.insetGrouped)
        .overlay {
            if viewModel.isLoading && !viewModel.hasLoadedOnce {
                ProgressView("Загрузка...")
            }
        }
        .navigationTitle("Wi-Fi")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await viewModel.loadInitialData()
        }
        .task {
            await viewModel.refreshSavedNetworks()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await viewModel.refreshSavedNetworks() }
        }
        .refreshable {
            await viewModel.load(trigger: .pullToRefresh)
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.networks.isEmpty {
            Section {
                ContentUnavailableView(
                    "Сетей нет",
                    systemImage: "wifi.slash",
                    description: Text("В личном кабинете пока не указано ни одной сети Wi-Fi.")
                )
            }
        } else {
            if let login = viewModel.serviceLogin {
                Section {
                    WifiCopyableRow(title: "Логин", value: login)
                } header: {
                    Text("Ваш логин")
                } footer: {
                    Text(viewModel.canRequestPassword
                         ? "Один для Wi-Fi и сервисов вуза. Пароль к нему приложение не видит. Если пароля ещё нет или он забыт, запросите его ниже — инструкции придут на почту личного кабинета."
                         : "Один для Wi-Fi и сервисов вуза. Пароль к нему приложение не видит: создать или восстановить его можно в личном кабинете, в разделе «Доступы к сервисам».")
                }
            }

            ForEach(viewModel.networks) { network in
                WifiNetworkSection(
                    network: network,
                    joinPresentation: viewModel.joinPresentation(for: network),
                    passwordRequest: viewModel.canRequestPassword ? viewModel.passwordRequest : nil,
                    onJoin: { Task { await viewModel.join(network) } },
                    onRequestPassword: { Task { await viewModel.requestPassword() } }
                )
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

    private var freshnessText: String? {
        guard let updatedAt = viewModel.updatedAt else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM, HH:mm"
        let prefix = viewModel.isCached ? "Данные из кэша" : "Обновлено"
        return "\(prefix): \(formatter.string(from: updatedAt))"
    }
}

private struct WifiNetworkSection: View {
    let network: WifiNetwork
    let joinPresentation: WifiAccessViewModel.JoinPresentation
    let passwordRequest: WifiAccessViewModel.PasswordRequestState?
    let onJoin: () -> Void
    let onRequestPassword: () -> Void

    var body: some View {
        Section {
            WifiNetworkHeaderRow(network: network)

            switch network.authentication {
            case let .sharedKey(key):
                WifiCopyableRow(title: "Ключ сети", value: key, isMonospaced: true)
                WifiJoinRow(presentation: joinPresentation, onJoin: onJoin)

            case let .personalLogin(settings):
                if let security = settings.security {
                    LabeledContent("Защита", value: security)
                }
                if let outer = settings.outerMethod {
                    LabeledContent("Метод EAP", value: outer)
                }
                if let inner = settings.innerMethod {
                    LabeledContent("Фаза 2", value: inner)
                }
                if settings.validatesServerCertificate == false {
                    LabeledContent("Сертификат", value: "Не проверять")
                }
                if let passwordRequest {
                    WifiPasswordRequestRow(state: passwordRequest, onRequest: onRequestPassword)
                }

            case .unrecognized:
                EmptyView()
            }
        } header: {
            Text(network.label)
        } footer: {
            if let footer {
                Text(footer)
            }
        }
    }

    private var footer: String? {
        var parts: [String] = []

        switch network.authentication {
        case .sharedKey:
            break
        case .personalLogin:
            if passwordRequest != nil {
                parts.append("Пароль запрашивает сам телефон — напрямую у сервера вуза. Перед запросом выключите VPN: с зарубежных адресов вуз запрос отклоняет.")
            }
        case .unrecognized:
            parts.append("Способ подключения в личном кабинете не указан.")
        }

        if network.webAuth {
            parts.append("После подключения откроется страница входа — войдите на ней своим логином и паролем.")
        }

        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}

private struct WifiNetworkHeaderRow: View {
    let network: WifiNetwork

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: "wifi")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.blue)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(network.ssid)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        switch network.authentication {
        case .sharedKey:
            return "Вход по ключу сети"
        case .personalLogin:
            return "Вход по личному логину"
        case .unrecognized:
            return "Сеть вуза"
        }
    }
}

private struct WifiCopyableRow: View {
    let title: String
    let value: String
    var isMonospaced = false

    @State private var isCopied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button(action: copy) {
            HStack(spacing: 12) {
                Text(title)
                    .foregroundStyle(.primary)

                Spacer(minLength: 12)

                if isCopied {
                    Label("Скопировано", systemImage: "checkmark")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.green)
                        .transition(.opacity)
                } else {
                    Text(value)
                        .font(isMonospaced ? .body.monospaced() : .body)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .transition(.opacity)
                }

                Image(systemName: "doc.on.doc")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Скопировать", systemImage: "doc.on.doc", action: copy)
        }
        .accessibilityLabel("\(title): \(value)")
        .accessibilityHint("Скопировать")
        .onDisappear { resetTask?.cancel() }
    }

    private func copy() {
        UIPasteboard.general.string = value
        HapticManager.shared.notification(.success)
        withAnimation(.easeOut(duration: 0.15)) { isCopied = true }

        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { isCopied = false }
        }
    }
}

private struct WifiJoinRow: View {
    let presentation: WifiAccessViewModel.JoinPresentation
    let onJoin: () -> Void

    var body: some View {
        switch presentation {
        case let .available(error):
            VStack(alignment: .leading, spacing: 6) {
                joinButton(title: error == nil ? "Подключить iPhone" : "Попробовать ещё раз")
                errorText(error)
            }
            .padding(.vertical, error == nil ? 0 : 2)

        case .joining:
            HStack(spacing: 10) {
                ProgressView()
                Text("Подключение…")
                    .foregroundStyle(.secondary)
            }

        case .saved:
            VStack(alignment: .leading, spacing: 2) {
                Label("Сеть сохранена в iPhone", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("iPhone подключится к ней сам, когда окажется рядом.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)

        case let .keyChanged(error):
            VStack(alignment: .leading, spacing: 6) {
                Label("Ключ сети сменился", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("В iPhone сеть сохранена со старым ключом и не подключится.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                joinButton(title: "Обновить в iPhone")
                errorText(error)
            }
            .padding(.vertical, 2)

        case .alreadyConnected:
            Label("iPhone уже в этой сети", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }

    private func joinButton(title: String) -> some View {
        Button(action: onJoin) {
            Label(title, systemImage: "wifi")
                .font(.body.weight(.semibold))
        }
    }

    @ViewBuilder
    private func errorText(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }
}

private struct WifiPasswordRequestRow: View {
    let state: WifiAccessViewModel.PasswordRequestState
    let onRequest: () -> Void

    @State private var isConfirming = false

    var body: some View {
        content
            .confirmationDialog("Запросить пароль?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Отправить письмо", action: onRequest)
                Button("Отмена", role: .cancel) { }
            } message: {
                Text("Вуз пришлёт инструкции по созданию или восстановлению пароля на почту, привязанную к личному кабинету.")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle:
            requestButton(title: "Запросить пароль")

        case .sending:
            HStack(spacing: 10) {
                ProgressView()
                Text("Отправляем запрос…")
                    .foregroundStyle(.secondary)
            }

        case let .sent(at):
            VStack(alignment: .leading, spacing: 6) {
                Label("Письмо отправлено", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Инструкции придут на почту личного кабинета. Не пришло за минуту — запросите ещё раз.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = WifiAccessViewModel.passwordRequestCooldown - context.date.timeIntervalSince(at)
                    if remaining > 0 {
                        Text("Запросить ещё раз можно через \(Self.format(remaining))")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        requestButton(title: "Запросить ещё раз")
                    }
                }
            }
            .padding(.vertical, 2)

        case let .failed(message):
            VStack(alignment: .leading, spacing: 6) {
                requestButton(title: "Попробовать ещё раз")
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            .padding(.vertical, 2)
        }
    }

    private func requestButton(title: String) -> some View {
        Button {
            isConfirming = true
        } label: {
            Label(title, systemImage: "envelope")
                .font(.body.weight(.semibold))
        }
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
