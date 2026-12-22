import Foundation
import UIKit

nonisolated final class DeviceIdentity: Sendable {
    static let shared = DeviceIdentity()

    private static let keychainService = "app.installation_id"
    private static let keychainAccount = "current"
    private static let platformPrefix = "ios"

    private let lock = NSLock()
    nonisolated(unsafe) private var cachedInstallationId: String?

    private init() {}

    var installationId: String? {
        lock.lock()
        defer { lock.unlock() }

        if let cachedInstallationId {
            return cachedInstallationId
        }

        if let stored = KeychainHelper.standard.read(
            service: Self.keychainService,
            account: Self.keychainAccount
        )?.trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty {
            cachedInstallationId = stored
            return stored
        }

        let minted = "\(Self.platformPrefix)-\(UUID().uuidString.lowercased())"
        guard KeychainHelper.standard.save(
            minted,
            service: Self.keychainService,
            account: Self.keychainAccount
        ) else {
            return nil
        }

        cachedInstallationId = minted
        return minted
    }

    @MainActor
    var vendorId: String? {
        UIDevice.current.identifierForVendor?.uuidString.lowercased()
    }
}
