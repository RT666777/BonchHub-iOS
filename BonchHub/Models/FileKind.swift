import SwiftUI
import UIKit

nonisolated enum FileKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case pdf
    case document
    case spreadsheet
    case presentation
    case image
    case media
    case archive
    case text
    case link
    case other

    var id: String { rawValue }

    init(fileName: String) {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        self = Self.byExtension[fileExtension] ?? .other
    }

    var symbolName: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .document: return "doc.text"
        case .spreadsheet: return "tablecells"
        case .presentation: return "rectangle.on.rectangle"
        case .image: return "photo"
        case .media: return "play.rectangle"
        case .archive: return "doc.zipper"
        case .text: return "text.alignleft"
        case .link: return "link"
        case .other: return "doc"
        }
    }

    var tint: Color {
        switch self {
        case .pdf: return .red
        case .document: return .blue
        case .spreadsheet: return .green
        case .presentation: return .orange
        case .image: return .purple
        case .media: return .pink
        case .archive: return .brown
        case .text: return .gray
        case .link: return .cyan
        case .other: return .secondary
        }
    }

    var uiTint: UIColor {
        switch self {
        case .pdf: return .systemRed
        case .document: return .systemBlue
        case .spreadsheet: return .systemGreen
        case .presentation: return .systemOrange
        case .image: return .systemPurple
        case .media: return .systemPink
        case .archive: return .systemBrown
        case .text: return .systemGray
        case .link: return .systemCyan
        case .other: return .secondaryLabel
        }
    }

    var title: String {
        switch self {
        case .pdf: return "PDF"
        case .document: return "Документы"
        case .spreadsheet: return "Таблицы"
        case .presentation: return "Презентации"
        case .image: return "Изображения"
        case .media: return "Медиа"
        case .archive: return "Архивы"
        case .text: return "Текст"
        case .link: return "Ссылки"
        case .other: return "Прочее"
        }
    }

    var singularTitle: String {
        switch self {
        case .pdf: return "PDF"
        case .document: return "Документ"
        case .spreadsheet: return "Таблица"
        case .presentation: return "Презентация"
        case .image: return "Изображение"
        case .media: return "Медиа"
        case .archive: return "Архив"
        case .text: return "Текст"
        case .link: return "Ссылка"
        case .other: return "Файл"
        }
    }

    private static let byExtension: [String: FileKind] = [
        "pdf": .pdf,
        "doc": .document, "docx": .document, "rtf": .document, "odt": .document, "pages": .document,
        "xls": .spreadsheet, "xlsx": .spreadsheet, "csv": .spreadsheet, "ods": .spreadsheet, "numbers": .spreadsheet,
        "ppt": .presentation, "pptx": .presentation, "odp": .presentation, "key": .presentation,
        "jpg": .image, "jpeg": .image, "png": .image, "heic": .image, "gif": .image,
        "bmp": .image, "tiff": .image, "webp": .image, "svg": .image,
        "mp4": .media, "mov": .media, "m4v": .media, "avi": .media, "mkv": .media,
        "mp3": .media, "wav": .media, "m4a": .media, "aac": .media,
        "zip": .archive, "rar": .archive, "7z": .archive, "tar": .archive, "gz": .archive,
        "txt": .text, "md": .text, "log": .text
    ]
}
