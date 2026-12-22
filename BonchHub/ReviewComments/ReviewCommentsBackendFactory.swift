import Foundation

@MainActor
enum ReviewCommentsBackendFactory {
    static func make() -> any ReviewCommentsBackend {
        DemoModeStore.isEnabled
            ? ReviewCommentsDemoBackend.shared
            : ReviewCommentsRemoteBackend()
    }
}
