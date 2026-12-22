import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class SpotlightFormModel {
    enum Phase: Equatable {
        case editing
        case sending
        case sent
    }

    let form: SpotlightForm
    private(set) var phase: Phase = .editing

    var texts: [String: String]
    var flags: [String: Bool]
    private(set) var errors: [String: String] = [:]
    private(set) var generalError: String?
    private(set) var rejectionCount = 0

    var keyboardLift: CGFloat = 0

    @ObservationIgnored private let initialTexts: [String: String]
    @ObservationIgnored private let initialFlags: [String: Bool]
    @ObservationIgnored private let send: @MainActor ([String: SpotlightAnswer]) async throws -> Void
    @ObservationIgnored private var visited: Set<String> = []
    @ObservationIgnored private var didTrySubmit = false

    init(form: SpotlightForm, send: @escaping @MainActor ([String: SpotlightAnswer]) async throws -> Void) {
        self.form = form
        self.send = send
        var texts: [String: String] = [:]
        var flags: [String: Bool] = [:]
        for field in form.fields {
            if field.kind == .consent {
                flags[field.key] = field.value?.flag ?? false
            } else {
                var value = field.value?.text ?? ""
                if field.kind == .choice, !(field.options ?? []).contains(value) { value = "" }
                texts[field.key] = value
            }
        }
        self.texts = texts
        self.flags = flags
        initialTexts = texts
        initialFlags = flags
    }

    var hasUnsentChanges: Bool {
        phase != .sent && (texts != initialTexts || flags != initialFlags)
    }

    var isLocked: Bool { phase != .editing }

    func text(_ key: String) -> Binding<String> {
        Binding(
            get: { self.texts[key] ?? "" },
            set: { value in
                guard self.texts[key] != value else { return }
                self.texts[key] = value
                self.clearError(key)
            }
        )
    }

    func select(_ option: String, for key: String) {
        guard !isLocked else { return }
        texts[key] = texts[key] == option ? "" : option
        clearError(key)
    }

    func toggle(_ key: String) {
        guard !isLocked else { return }
        flags[key] = !(flags[key] ?? false)
        clearError(key)
    }

    func leave(_ key: String) {
        visited.insert(key)
        guard let field = field(key) else { return }
        let value = texts[key] ?? ""
        guard didTrySubmit || !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if let problem = Self.problem(field, text: value, flag: flags[key]) {
            errors[key] = problem
        }
    }

    private func clearError(_ key: String) {
        if errors[key] != nil {
            errors[key] = nil
        }
        generalError = nil
    }

    private func field(_ key: String) -> SpotlightFormField? {
        form.fields.first { $0.key == key }
    }

    @discardableResult
    func submit() async -> String? {
        guard phase == .editing else { return nil }
        didTrySubmit = true
        generalError = nil

        var problems: [String: String] = [:]
        for field in form.fields {
            if let problem = Self.problem(field, text: texts[field.key] ?? "", flag: flags[field.key]) {
                problems[field.key] = problem
            }
        }
        if !problems.isEmpty {
            errors = problems
            rejectionCount += 1
            return form.fields.first { problems[$0.key] != nil }?.key
        }

        phase = .sending
        do {
            try await send(answers)
            withAnimation(.smooth(duration: 0.45)) {
                phase = .sent
            }
            return nil
        } catch {
            phase = .editing
            rejectionCount += 1
            let refusal = Self.refusal(from: error)
            if let key = refusal.field, field(key) != nil {
                errors[key] = refusal.message
                return key
            }
            generalError = refusal.message
            return nil
        }
    }

    var answers: [String: SpotlightAnswer] {
        var result: [String: SpotlightAnswer] = [:]
        for field in form.fields {
            if field.kind == .consent {
                result[field.key] = .flag(flags[field.key] ?? false)
                continue
            }
            let value = Self.cleaned(texts[field.key] ?? "", kind: field.kind)
            if !value.isEmpty {
                result[field.key] = .text(value)
            }
        }
        return result
    }

    nonisolated static func cleaned(_ text: String, kind: SpotlightFormField.Kind) -> String {
        switch kind {
        case .email:
            text.filter { !$0.isWhitespace }
        case .longText:
            text.trimmingCharacters(in: .whitespacesAndNewlines)
        default:
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    nonisolated static func problem(_ field: SpotlightFormField, text: String, flag: Bool?) -> String? {
        if field.kind == .consent {
            return field.required && flag != true ? "Без этого не получится отправить." : nil
        }
        let value = cleaned(text, kind: field.kind)
        if value.isEmpty {
            guard field.required else { return nil }
            return switch field.kind {
            case .choice: "Выберите вариант."
            case .email: "Впишите почту."
            case .phone: "Впишите номер."
            default: "Заполните это поле."
            }
        }
        if let limit = maxLength[field.kind], value.count > limit {
            return "Не длиннее \(limit) символов."
        }
        switch field.kind {
        case .email:
            return isEmail(value) ? nil : "Похоже, в адресе опечатка."
        case .phone:
            let digits = value.filter(\.isNumber).count
            let allowed = value.allSatisfy { $0.isNumber || " +()-.".contains($0) }
            return allowed && (6...15).contains(digits) ? nil : "Похоже, в номере опечатка."
        case .choice:
            return (field.options ?? []).contains(value) ? nil : "Выберите вариант."
        default:
            return nil
        }
    }

    nonisolated static let maxLength: [SpotlightFormField.Kind: Int] = [
        .email: 254, .phone: 32, .text: 200, .longText: 1000,
    ]

    nonisolated static func isEmail(_ value: String) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...64).contains(parts[0].count) else { return false }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard domain.count >= 2, domain.dropLast().allSatisfy({ !$0.isEmpty }),
              let zone = domain.last, zone.count >= 2 else { return false }
        return true
    }

    nonisolated static func refusal(from error: Error) -> (message: String, field: String?) {
        if let error = error as? APIClientError {
            switch error {
            case let .httpStatus(status, body):
                if let body, let data = body.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let detail = json["detail"] as? [String: Any],
                   let message = detail["message"] as? String, !message.isEmpty, status < 500 {
                    return (message, detail["field"] as? String)
                }
                if status == 409 || status == 404 {
                    return ("Эта форма больше не принимает ответы.", nil)
                }
                return ("Сервер не ответил. Попробуйте ещё раз чуть позже.", nil)
            case let .rateLimited(notice):
                return (notice.summary(), nil)
            case .missingSession, .sessionExpired:
                return ("Войдите в аккаунт и попробуйте ещё раз.", nil)
            case let .unsupported(message):
                return (message, nil)
            }
        }
        if (error as? URLError) != nil {
            return ("Нет связи. Проверьте интернет и попробуйте ещё раз.", nil)
        }
        return ("Не отправилось. Попробуйте ещё раз.", nil)
    }
}
