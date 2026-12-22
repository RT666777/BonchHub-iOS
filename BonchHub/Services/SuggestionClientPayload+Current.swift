import Foundation

extension SuggestionClientPayload {
    static var current: SuggestionClientPayload {
        let info = Bundle.main.infoDictionary
        return SuggestionClientPayload(
            platform: "ios",
            app_version: info?["CFBundleShortVersionString"] as? String,
            app_build: info?["CFBundleVersion"] as? String,
            os_version: systemVersion,
            device_model: modelIdentifier
        )
    }

    private static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let base = "\(version.majorVersion).\(version.minorVersion)"
        return version.patchVersion > 0 ? "\(base).\(version.patchVersion)" : base
    }

    private static var modelIdentifier: String? {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"],
           !simulated.isEmpty {
            return simulated
        }
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
        return machine.isEmpty ? nil : machine
    }
}
