import SwiftUI

private enum FormPalette {
    static let fieldFill = Color.white.opacity(0.1)
    static let fieldFillFocused = Color.white.opacity(0.16)
    static let fieldStroke = Color.white.opacity(0.16)
    static let fieldStrokeFocused = Color.white.opacity(0.55)
    static let problem = Color(red: 1, green: 0.6, blue: 0.58)
    static let label = Color.white.opacity(0.58)
}

struct SpotlightFormFields: View {
    @Bindable var model: SpotlightFormModel
    var focus: FocusState<String?>.Binding
    let submit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.form.fields) { field in
                Group {
                    switch field.kind {
                    case .choice:
                        SpotlightChoiceField(
                            field: field,
                            selection: model.texts[field.key] ?? "",
                            error: model.errors[field.key],
                            select: { model.select($0, for: field.key) }
                        )
                    case .consent:
                        SpotlightConsentRow(
                            field: field,
                            isOn: model.flags[field.key] ?? false,
                            error: model.errors[field.key],
                            toggle: { model.toggle(field.key) }
                        )
                    default:
                        SpotlightTextField(
                            field: field,
                            text: model.text(field.key),
                            error: model.errors[field.key],
                            focus: focus,
                            returnKey: nextTextField(after: field) == nil ? .send : .next,
                            onReturn: { advance(from: field) },
                            onLeave: { model.leave(field.key) }
                        )
                    }
                }
                .id(field.key)
            }

            if let message = model.generalError {
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(FormPalette.problem)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .accessibilityAddTraits(.updatesFrequently)
            }

            SpotlightPrimaryButton(
                title: model.form.submitTitle,
                isBusy: model.phase == .sending,
                action: submit
            )
            .padding(.top, 14)
            .keyframeAnimator(
                initialValue: CGFloat.zero,
                trigger: reduceMotion ? 0 : model.rejectionCount
            ) { content, offset in
                content.offset(x: offset)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(-9, duration: 0.07)
                    SpringKeyframe(8, duration: 0.08)
                    SpringKeyframe(-5, duration: 0.08)
                    SpringKeyframe(3, duration: 0.08)
                    SpringKeyframe(0, duration: 0.12)
                }
            }
        }
        .disabled(model.isLocked)
        .animation(.snappy(duration: 0.28), value: model.errors)
        .animation(.snappy(duration: 0.28), value: model.generalError)
        .sensoryFeedback(.error, trigger: model.rejectionCount)
    }

    private var textFields: [SpotlightFormField] {
        model.form.fields.filter { $0.kind != .choice && $0.kind != .consent }
    }

    private func nextTextField(after field: SpotlightFormField) -> SpotlightFormField? {
        guard let index = textFields.firstIndex(of: field), textFields.indices.contains(index + 1) else { return nil }
        return textFields[index + 1]
    }

    private func advance(from field: SpotlightFormField) {
        if let next = nextTextField(after: field) {
            focus.wrappedValue = next.key
        } else {
            submit()
        }
    }
}

private struct SpotlightTextField: View {
    let field: SpotlightFormField
    @Binding var text: String
    let error: String?
    var focus: FocusState<String?>.Binding
    let returnKey: SubmitLabel
    let onReturn: () -> Void
    let onLeave: () -> Void

    @State private var wasFocused = false

    private var isFocused: Bool { focus.wrappedValue == field.key }
    private var isRaised: Bool { isFocused || !text.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                Text(field.label)
                    .font(.body)
                    .foregroundStyle(error != nil && !isFocused ? FormPalette.problem : FormPalette.label)
                    .lineLimit(1)
                    .scaleEffect(isRaised ? 0.76 : 1, anchor: .topLeading)
                    .offset(y: isRaised ? 0 : 9.5)
                    .accessibilityHidden(true)

                input
                    .padding(.top, 19)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isFocused ? FormPalette.fieldFillFocused : FormPalette.fieldFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture { focus.wrappedValue = field.key }

            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(FormPalette.problem)
                    .padding(.horizontal, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.snappy(duration: 0.24), value: isRaised)
        .animation(.easeOut(duration: 0.18), value: isFocused)
    }

    private var input: some View {
        TextField(
            "",
            text: $text,
            prompt: isFocused ? field.placeholder.map { Text($0).foregroundStyle(Color.white.opacity(0.32)) } : nil,
            axis: field.kind == .longText ? .vertical : .horizontal
        )
        .lineLimit(field.kind == .longText ? 1...5 : 1...1)
        .font(.body)
        .foregroundStyle(.white)
        .tint(.white)
        .focused(focus, equals: field.key)
        .keyboardType(keyboard)
        .textContentType(contentType)
        .textInputAutocapitalization(capitalization)
        .autocorrectionDisabled(field.kind == .email || field.kind == .phone)
        .submitLabel(returnKey)
        .onSubmit(onReturn)
        .accessibilityLabel(field.label)
        .accessibilityHint(field.placeholder ?? "")
        .onChange(of: isFocused) { _, focused in
            if focused {
                wasFocused = true
            } else if wasFocused {
                onLeave()
            }
        }
    }

    private var strokeColor: Color {
        if error != nil { return FormPalette.problem.opacity(0.9) }
        return isFocused ? FormPalette.fieldStrokeFocused : FormPalette.fieldStroke
    }

    private var keyboard: UIKeyboardType {
        switch field.kind {
        case .email: .emailAddress
        case .phone: .phonePad
        default: .default
        }
    }

    private var contentType: UITextContentType? {
        switch field.kind {
        case .email: .emailAddress
        case .phone: .telephoneNumber
        default: nil
        }
    }

    private var capitalization: TextInputAutocapitalization {
        switch field.kind {
        case .email, .phone: .never
        default: .sentences
        }
    }
}

private struct SpotlightChoiceField: View {
    let field: SpotlightFormField
    let selection: String
    let error: String?
    let select: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(field.label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(error != nil ? FormPalette.problem : Color.white.opacity(0.72))
                .accessibilityAddTraits(.isHeader)

            TagFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(field.options ?? [], id: \.self) { option in
                    chip(option)
                }
            }

            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(FormPalette.problem)
                    .padding(.horizontal, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 4)
        .animation(.snappy(duration: 0.25), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ option: String) -> some View {
        let isSelected = option == selection
        return Button {
            select(option)
        } label: {
            HStack(spacing: 6) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
                Text(option)
                    .lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? Color.black : Color.white)
            .padding(.horizontal, 15)
            .frame(minHeight: 40)
            .background(Capsule().fill(isSelected ? Color.white : FormPalette.fieldFill))
            .overlay(
                Capsule().strokeBorder(
                    error != nil ? FormPalette.problem.opacity(0.7) : FormPalette.fieldStroke,
                    lineWidth: isSelected ? 0 : 1
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(SpotlightPressStyle())
        .accessibilityLabel(option)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SpotlightConsentRow: View {
    let field: SpotlightFormField
    let isOn: Bool
    let error: String?
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(symbolColor)
                        .contentTransition(.symbolEffect(.replace))
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
                    Text(field.label)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.86))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(SpotlightPressStyle())
            .accessibilityLabel(field.label)
            .accessibilityValue(isOn ? "Отмечено" : "Не отмечено")
            .accessibilityAddTraits(isOn ? .isSelected : [])

            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(FormPalette.problem)
                    .padding(.leading, 36)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .sensoryFeedback(.selection, trigger: isOn)
    }

    private var symbolColor: Color {
        if isOn { return .white }
        return error != nil ? FormPalette.problem : Color.white.opacity(0.5)
    }
}

struct SpotlightFormSuccess: View {
    let title: String
    let message: String?
    let done: () -> Void

    @State private var isDrawn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .leading) {
                Color.clear.frame(width: 60, height: 60)
                if isDrawn {
                    checkmark
                }
            }
            .padding(.bottom, 18)
            .accessibilityHidden(true)

            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)

            if let message, !message.isEmpty {
                Text(message)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineSpacing(2)
                    .padding(.top, 10)
            }

            SpotlightPrimaryButton(title: "Готово", isBusy: false, action: done)
                .padding(.top, 26)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(.success, trigger: isDrawn) { _, drawn in drawn }
        .task {
            try? await Task.sleep(for: .milliseconds(180))
            isDrawn = true
            UIAccessibility.post(notification: .announcement, argument: title)
        }
    }

    @ViewBuilder
    private var checkmark: some View {
        let image = Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 58, weight: .semibold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.black, .white)
        if #available(iOS 26.0, *) {
            image.transition(.symbolEffect(.drawOn))
        } else {
            image.transition(.scale(scale: 0.5).combined(with: .opacity))
        }
    }
}

struct SpotlightPrimaryButton: View {
    let title: String
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        let label = ZStack {
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .opacity(isBusy ? 0 : 1)
            if isBusy {
                ProgressView()
                    .tint(.black)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.18), value: isBusy)

        Group {
            if #available(iOS 26.0, *) {
                Button(action: action) { label }
                    .buttonStyle(.glassProminent)
            } else {
                Button(action: action) { label }
                    .buttonStyle(.borderedProminent)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(.white)
        .allowsHitTesting(!isBusy)
        .accessibilityLabel(isBusy ? "Отправляется" : title)
    }
}

private struct SpotlightPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}
