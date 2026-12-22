import Foundation

@MainActor
final class ChatMediaUploadProgressCenter {
    static let shared = ChatMediaUploadProgressCenter()

    private var progressByKey: [String: Double] = [:]
    private var observers: [String: [UUID: (Double?) -> Void]] = [:]

    private init() {}

    func progress(for key: String) -> Double? {
        progressByKey[key]
    }

    func set(_ progress: Double?, for key: String) {
        guard progressByKey[key] != progress else { return }
        progressByKey[key] = progress
        guard let keyed = observers[key] else { return }
        for observer in keyed.values {
            observer(progress)
        }
    }

    func observe(_ key: String, _ observer: @escaping (Double?) -> Void) -> UUID {
        let token = UUID()
        observers[key, default: [:]][token] = observer
        observer(progressByKey[key])
        return token
    }

    func removeObserver(_ token: UUID, for key: String) {
        observers[key]?[token] = nil
        if observers[key]?.isEmpty == true {
            observers[key] = nil
        }
    }
}
