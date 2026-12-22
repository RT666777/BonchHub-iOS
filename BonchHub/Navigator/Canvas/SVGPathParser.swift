import CoreGraphics
import Foundation

nonisolated enum SVGPathParser {
    enum Failure: LocalizedError {
        case unsupportedCommand(Character)
        case malformedNumbers(Character)

        var errorDescription: String? {
            switch self {
            case .unsupportedCommand(let command):
                return "В плане этажа встретилась команда пути «\(command)», которую разбор не поддерживает."
            case .malformedNumbers(let command):
                return "У команды пути «\(command)» неверное число аргументов."
            }
        }
    }

    static func path(from data: String) throws -> CGPath {
        let path = CGMutablePath()
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero

        var scanner = Scanner(source: data)

        while let command = scanner.nextCommand() {
            let isRelative = command.isLowercase
            let numbers = scanner.nextNumbers()

            func point(_ index: Int) -> CGPoint {
                let raw = CGPoint(x: numbers[index], y: numbers[index + 1])
                return isRelative ? CGPoint(x: current.x + raw.x, y: current.y + raw.y) : raw
            }

            switch Character(command.lowercased()) {
            case "m":
                guard numbers.count >= 2, numbers.count.isMultiple(of: 2) else {
                    throw Failure.malformedNumbers(command)
                }
                for index in stride(from: 0, to: numbers.count, by: 2) {
                    let target = point(index)
                    if index == 0 {
                        path.move(to: target)
                        subpathStart = target
                    } else {
                        path.addLine(to: target)
                    }
                    current = target
                }

            case "l":
                guard numbers.count >= 2, numbers.count.isMultiple(of: 2) else {
                    throw Failure.malformedNumbers(command)
                }
                for index in stride(from: 0, to: numbers.count, by: 2) {
                    let target = point(index)
                    path.addLine(to: target)
                    current = target
                }

            case "h":
                guard !numbers.isEmpty else { throw Failure.malformedNumbers(command) }
                for value in numbers {
                    current = CGPoint(x: isRelative ? current.x + value : value, y: current.y)
                    path.addLine(to: current)
                }

            case "v":
                guard !numbers.isEmpty else { throw Failure.malformedNumbers(command) }
                for value in numbers {
                    current = CGPoint(x: current.x, y: isRelative ? current.y + value : value)
                    path.addLine(to: current)
                }

            case "c":
                guard numbers.count >= 6, numbers.count.isMultiple(of: 6) else {
                    throw Failure.malformedNumbers(command)
                }
                for index in stride(from: 0, to: numbers.count, by: 6) {
                    let target = point(index + 4)
                    path.addCurve(
                        to: target,
                        control1: point(index),
                        control2: point(index + 2)
                    )
                    current = target
                }

            case "z":
                path.closeSubpath()
                current = subpathStart

            default:
                throw Failure.unsupportedCommand(command)
            }
        }

        return path.copy() ?? path
    }
}

nonisolated private struct Scanner {
    private let bytes: [UInt8]
    private var index: Int = 0

    init(source: String) {
        bytes = Array(source.utf8)
    }

    mutating func nextCommand() -> Character? {
        skipSeparators()
        guard index < bytes.count else { return nil }
        let byte = bytes[index]
        guard isLetter(byte) else { return nil }
        index += 1
        return Character(UnicodeScalar(byte))
    }

    mutating func nextNumbers() -> [CGFloat] {
        var result: [CGFloat] = []
        while let value = nextNumber() { result.append(value) }
        return result
    }

    private mutating func nextNumber() -> CGFloat? {
        skipSeparators()
        guard index < bytes.count else { return nil }
        guard !isLetter(bytes[index]) else { return nil }

        let start = index
        if bytes[index] == UInt8(ascii: "-") || bytes[index] == UInt8(ascii: "+") { index += 1 }
        while index < bytes.count, isNumeric(bytes[index]) { index += 1 }
        if index < bytes.count, bytes[index] | 0x20 == UInt8(ascii: "e") {
            index += 1
            if index < bytes.count,
               bytes[index] == UInt8(ascii: "-") || bytes[index] == UInt8(ascii: "+") {
                index += 1
            }
            while index < bytes.count, isNumeric(bytes[index]) { index += 1 }
        }

        guard index > start else {
            index += 1
            return nil
        }
        guard let value = Double(String(decoding: bytes[start..<index], as: UTF8.self)) else {
            return nil
        }
        return CGFloat(value)
    }

    private mutating func skipSeparators() {
        while index < bytes.count, isSeparator(bytes[index]) { index += 1 }
    }

    private func isSeparator(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: ",")
            || byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") || byte == UInt8(ascii: "\t")
    }

    private func isLetter(_ byte: UInt8) -> Bool {
        let lower = byte | 0x20
        return lower >= UInt8(ascii: "a") && lower <= UInt8(ascii: "z")
            && byte != UInt8(ascii: "e") && byte != UInt8(ascii: "E")
    }

    private func isNumeric(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")) || byte == UInt8(ascii: ".")
    }
}
