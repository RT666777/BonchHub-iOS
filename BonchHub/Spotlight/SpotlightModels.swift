import Foundation

struct Spotlight: Decodable, Identifiable, Equatable, Sendable {
    struct Photo: Decodable, Equatable, Sendable {
        let url: String
        let width: Int?
        let height: Int?
    }

    struct Action: Decodable, Equatable, Sendable {
        let title: String
        let link: String
    }

    let id: Int
    let trigger: String
    let eyebrow: String?
    let title: String
    let body: String
    let image: Photo?
    let action: Action?
    var form: SpotlightForm? = nil

    var imageURL: URL? {
        image.flatMap { URL(string: $0.url) }
    }
}

struct SpotlightForm: Codable, Equatable, Sendable {
    var fields: [SpotlightFormField]
    var submitTitle: String
    var successTitle: String
    var successBody: String?

    static let maxFields = 6
    static let defaultSubmitTitle = "Отправить"
    static let defaultSuccessTitle = "Спасибо!"
}

struct SpotlightFormField: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case email
        case phone
        case text
        case longText
        case choice
        case consent

        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Kind(rawValue: raw) ?? .text
        }
    }

    var key: String
    var kind: Kind
    var label: String
    var placeholder: String?
    var required: Bool
    var options: [String]?
    var value: SpotlightAnswer?

    var id: String { key }

    private enum CodingKeys: String, CodingKey {
        case key, kind, label, placeholder, required, options, value
    }

    init(
        key: String,
        kind: Kind,
        label: String,
        placeholder: String? = nil,
        required: Bool = false,
        options: [String]? = nil,
        value: SpotlightAnswer? = nil
    ) {
        self.key = key
        self.kind = kind
        self.label = label
        self.placeholder = placeholder
        self.required = required
        self.options = options
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        kind = try container.decode(Kind.self, forKey: .kind)
        label = try container.decode(String.self, forKey: .label)
        placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
        required = try container.decodeIfPresent(Bool.self, forKey: .required) ?? false
        options = try container.decodeIfPresent([String].self, forKey: .options)
        value = try? container.decodeIfPresent(SpotlightAnswer.self, forKey: .value)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encode(kind, forKey: .kind)
        try container.encode(label, forKey: .label)
        try container.encodeIfPresent(placeholder, forKey: .placeholder)
        try container.encode(required, forKey: .required)
        if kind == .choice {
            try container.encode(options ?? [], forKey: .options)
        }
    }
}

enum SpotlightAnswer: Codable, Equatable, Sendable {
    case text(String)
    case flag(Bool)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .text(text): try container.encode(text)
        case let .flag(flag): try container.encode(flag)
        }
    }

    var text: String? {
        if case let .text(text) = self { text } else { nil }
    }

    var flag: Bool? {
        if case let .flag(flag) = self { flag } else { nil }
    }
}

extension Spotlight {
    enum LinkTarget: Equatable {
        case inApp(DeepLink)
        case external(URL)
    }

    var linkTarget: LinkTarget? {
        guard let raw = action?.link.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let deepLink = DeepLink(urlString: raw) {
            return .inApp(deepLink)
        }
        guard !DeepLink.isAppScheme(raw), let url = URL(string: raw) else { return nil }
        return .external(url)
    }
}

enum SpotlightTrigger: Hashable, Sendable {
    case launch
    case tab(String)

    var key: String {
        switch self {
        case .launch: "launch"
        case let .tab(slug): "tab:\(slug)"
        }
    }
}

enum SpotlightEvent: String, Codable, Sendable {
    case shown
    case dismissed
    case action
}

