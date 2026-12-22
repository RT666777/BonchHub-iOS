import AppIntents
import WidgetKit

struct ToggleTaskFromWidgetIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Отметить задачу"
    static let isDiscoverable = false

    @Parameter(title: "Задача")
    var clientID: String

    @Parameter(title: "Выполнена")
    var value: Bool

    init() {}

    init(clientID: String) {
        self.clientID = clientID
    }

    func perform() async throws -> some IntentResult {
        TaskWidgetBridge.record(.init(clientID: clientID, isCompleted: value))
        return .result()
    }
}
