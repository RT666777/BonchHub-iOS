import Foundation
import NetworkExtension

enum WifiNetworkJoiner {
    enum Outcome: Equatable {
        case saved
        case alreadyConnected
        case declined
    }

    enum JoinError: LocalizedError, Equatable {
        case invalidKey
        case notInForeground
        case managedBySystem
        case failed

        var errorDescription: String? {
            switch self {
            case .invalidKey:
                return "iPhone не принял ключ сети. Скопируйте его и подключитесь в настройках Wi-Fi."
            case .notInForeground:
                return "Подключение прервалось: приложение ушло в фон. Попробуйте ещё раз."
            case .managedBySystem:
                return "Эту сеть настраивает профиль устройства — изменить её из приложения нельзя."
            case .failed:
                return "Не удалось добавить сеть. Скопируйте ключ и подключитесь в настройках Wi-Fi."
            }
        }
    }

    static func canJoin(_ network: WifiNetwork) -> Bool {
        if case .sharedKey = network.authentication { return true }
        return false
    }

    static func join(_ network: WifiNetwork) async throws -> Outcome {
        guard case let .sharedKey(passphrase) = network.authentication else {
            throw JoinError.failed
        }

        if DemoModeStore.isEnabled {
            return .saved
        }

        let configuration = NEHotspotConfiguration(ssid: network.ssid, passphrase: passphrase, isWEP: false)
        configuration.joinOnce = false

        do {
            try await NEHotspotConfigurationManager.shared.apply(configuration)
            return .saved
        } catch {
            return try outcome(for: error)
        }
    }

    static func savedSSIDs() async -> Set<String> {
        if DemoModeStore.isEnabled {
            return []
        }
        return Set(await NEHotspotConfigurationManager.shared.configuredSSIDs())
    }

    private static func outcome(for error: Error) throws -> Outcome {
        let nsError = error as NSError
        guard nsError.domain == NEHotspotConfigurationErrorDomain,
              let code = NEHotspotConfigurationError(rawValue: nsError.code) else {
            throw JoinError.failed
        }

        switch code {
        case .alreadyAssociated:
            return .alreadyConnected
        case .userDenied:
            return .declined
        case .invalidWPAPassphrase, .invalidSSID:
            throw JoinError.invalidKey
        case .applicationIsNotInForeground:
            throw JoinError.notInForeground
        case .systemConfiguration:
            throw JoinError.managedBySystem
        default:
            throw JoinError.failed
        }
    }
}
