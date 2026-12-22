import PhotosUI
import SwiftUI

struct DatingModesField: View {
    @Binding var modes: [DatingMode]

    private static let order: [DatingMode] = [.friendship, .study, .relationship]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Self.order) { mode in
                let isOn = modes.contains(mode)
                Button {
                    if isOn { modes.removeAll { $0 == mode } } else { modes.append(mode) }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: mode.systemImage)
                            .font(.title2)
                            .foregroundStyle(isOn ? Color.datingAccent : .secondary)
                            .frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.lookingFor).font(.headline)
                            Text(mode.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(isOn ? Color.datingAccent : Color(UIColor.tertiaryLabel))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(16)
                    .background(DatingMetrics.cardFill, in: .rect(cornerRadius: 20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(isOn ? Color.datingAccent : .clear, lineWidth: 2)
                    }
                    .contentShape(.rect(cornerRadius: 20))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: modes)
        .animation(.snappy, value: modes)
    }
}

struct DatingBirthDateField: View {
    @Binding var birthDate: DatingBirthDate?

    private var calendar: Calendar { DatingRules.moscow }

    private var date: Binding<Date> {
        Binding(
            get: {
                if let birthDate,
                   let date = calendar.date(from: DateComponents(year: birthDate.year, month: birthDate.month, day: birthDate.day, hour: 12)) {
                    return date
                }
                return calendar.date(byAdding: .year, value: -(DatingRules.minAge + 1), to: Date()) ?? Date()
            },
            set: { newValue in
                let parts = calendar.dateComponents([.year, .month, .day], from: newValue)
                birthDate = DatingBirthDate(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
            }
        )
    }

    var body: some View {
        VStack(spacing: 12) {
            DatePicker("Дата рождения", selection: date, in: DatingRules.birthDateBounds(now: Date()), displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .environment(\.timeZone, calendar.timeZone)
            ZStack {
                if let birthDate {
                    Text("Вам \(DatingFormat.years(DatingRules.age(birth: birthDate, now: Date())))")
                        .font(.title3.weight(.semibold))
                        .contentTransition(.numericText())
                        .transition(.blurReplace)
                } else {
                    Text("Выберите дату рождения")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .transition(.blurReplace)
                }
            }
            .animation(.smooth(duration: 0.35), value: birthDate)
            Text("На анкете будет только возраст, дата рождения никому не видна.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

struct DatingGenderField: View {
    @Binding var gender: DatingGender?
    @Binding var audience: DatingAudience?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Я").font(.headline)
                choice(DatingGender.allCases, selection: $gender, title: \.title)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Показывать мне").font(.headline)
                choice(DatingAudience.allCases, selection: $audience, title: \.title)
            }
            Text("Пол нужен только для режима «Отношения». В дружбе и учёбе он не фильтр.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .sensoryFeedback(.selection, trigger: gender)
        .sensoryFeedback(.selection, trigger: audience)
    }

    private func choice<Value: Hashable & Identifiable>(
        _ values: [Value],
        selection: Binding<Value?>,
        title: KeyPath<Value, String>
    ) -> some View {
        HStack(spacing: 10) {
            ForEach(values) { value in
                let isOn = selection.wrappedValue == value
                Button {
                    selection.wrappedValue = value
                } label: {
                    Text(value[keyPath: title])
                        .font(.body.weight(isOn ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .foregroundStyle(isOn ? Color.white : Color.primary)
                        .background(isOn ? Color.datingAccent : DatingMetrics.cardFill, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .animation(.snappy, value: selection.wrappedValue)
    }
}

struct DatingPhotoGrid: View {
    @Binding var photos: [DatingPhoto]

    @State private var store = DatingStore.shared
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isPickerPresented = false
    @State private var uploading = 0
    @State private var errorText: String?

    private var freeSlots: Int { max(0, DatingRules.maxPhotos - photos.count - uploading) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatingPhotoGridLayout(spacing: 8) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { slot, photo in
                    photoTile(photo, slot: slot)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
                ForEach(photos.count..<DatingRules.maxPhotos, id: \.self) { slot in
                    emptyTile(slot)
                }
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else {
                Text("От 1 до 6 фото. Первое — главное. Чтобы поменять порядок, удерживайте и перетащите.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .photosPicker(
            isPresented: $isPickerPresented,
            selection: $pickerItems,
            maxSelectionCount: max(1, freeSlots),
            selectionBehavior: .ordered,
            matching: .images
        )
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            pickerItems = []
            Task { await upload(items) }
        }
        .animation(.snappy, value: photos)
        .animation(.snappy, value: uploading)
        .sensoryFeedback(.impact(weight: .light), trigger: photos)
    }

    private func photoTile(_ photo: DatingPhoto, slot: Int) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: slot == 0 ? DatingMetrics.innerRadius : DatingMetrics.thumbRadius,
            style: .continuous
        )
        return DatingPhotoView(photo: photo)
            .clipShape(shape)
            .contentShape(shape)
            .overlay(alignment: .topTrailing) {
                Button {
                    photos.removeAll { $0.id == photo.id }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 28, height: 28)
                        .datingGlass(interactive: true, in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Удалить фото \(slot + 1)")
            }
            .overlay(alignment: .bottomLeading) {
                if slot == 0 {
                    Text("Главное")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .datingGlass(in: .capsule)
                        .padding(8)
                }
            }
            .draggable(photo.id) {
                DatingPhotoView(photo: photo)
                    .frame(width: 80, height: 100)
                    .clipShape(.rect(cornerRadius: 14))
            }
            .dropDestination(for: String.self) { ids, _ in
                move(ids.first, to: slot)
            }
            .accessibilityLabel(slot == 0 ? "Главное фото" : "Фото \(slot + 1)")
            .accessibilityActions {
                if slot > 0 {
                    Button("Сделать главным") { move(photo.id, to: 0) }
                    Button("Сдвинуть раньше") { move(photo.id, to: slot - 1) }
                }
                if slot < photos.count - 1 {
                    Button("Сдвинуть позже") { move(photo.id, to: slot + 1) }
                }
            }
    }

    @ViewBuilder
    private func emptyTile(_ slot: Int) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: slot == 0 ? DatingMetrics.innerRadius : DatingMetrics.thumbRadius,
            style: .continuous
        )
        if slot < photos.count + uploading {
            shape
                .fill(Color(UIColor.tertiarySystemFill))
                .overlay { ProgressView() }
                .accessibilityLabel("Фото загружается")
        } else {
            Button {
                errorText = nil
                isPickerPresented = true
            } label: {
                shape
                    .fill(Color(UIColor.tertiarySystemFill))
                    .overlay {
                        shape.strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    }
                    .overlay {
                        Image(systemName: "plus")
                            .font(slot == 0 ? .title.weight(.semibold) : .title3.weight(.semibold))
                            .foregroundStyle(Color.datingAccent)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Добавить фото")
        }
    }

    @discardableResult
    private func move(_ id: String?, to slot: Int) -> Bool {
        guard let id, let from = photos.firstIndex(where: { $0.id == id }), from != slot else { return false }
        var reordered = photos
        let photo = reordered.remove(at: from)
        reordered.insert(photo, at: min(slot, reordered.count))
        withAnimation(.snappy) { photos = reordered }
        return true
    }

    private func upload(_ items: [PhotosPickerItem]) async {
        let accepted = Array(items.prefix(freeSlots))
        uploading += accepted.count
        for item in accepted {
            defer { uploading -= 1 }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoPreparation.Failure.unreadable }
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try DatingPhotoCropper.prepare(data)
                }.value
                let photo = try await store.uploadPhoto(prepared)
                photos.append(photo)
            } catch {
                errorText = DatingStore.message(for: error)
            }
        }
    }
}

struct DatingPhotoGridLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let cell = (width - spacing * 2) / 3
        let height = cell / DatingMetrics.photoAspect
        return CGSize(width: width, height: height * 3 + spacing * 2)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cellWidth = (bounds.width - spacing * 2) / 3
        let cellHeight = cellWidth / DatingMetrics.photoAspect
        func frame(_ column: CGFloat, _ row: CGFloat, _ columns: CGFloat = 1, _ rows: CGFloat = 1) -> CGRect {
            CGRect(
                x: bounds.minX + column * (cellWidth + spacing),
                y: bounds.minY + row * (cellHeight + spacing),
                width: cellWidth * columns + spacing * (columns - 1),
                height: cellHeight * rows + spacing * (rows - 1)
            )
        }
        let frames = [frame(0, 0, 2, 2), frame(2, 0), frame(2, 1), frame(0, 2), frame(1, 2), frame(2, 2)]
        for (index, subview) in subviews.enumerated() where index < frames.count {
            let rect = frames[index]
            subview.place(at: rect.origin, proposal: ProposedViewSize(width: rect.width, height: rect.height))
        }
    }
}

nonisolated enum DatingPhotoCropper {
    static func prepare(_ data: Data) throws -> PreparedPhoto {
        guard let image = UIImage(data: data) else { throw PhotoPreparation.Failure.unreadable }
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let aspect = DatingMetrics.photoAspect
        var crop = CGRect(origin: .zero, size: size)
        if size.width / size.height > aspect {
            crop.size.width = size.height * aspect
            crop.origin.x = (size.width - crop.width) / 2
        } else {
            crop.size.height = size.width / aspect
            crop.origin.y = (size.height - crop.height) * 0.35
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let cropped = UIGraphicsImageRenderer(size: crop.size, format: format).image { _ in
            image.draw(in: CGRect(x: -crop.minX, y: -crop.minY, width: size.width, height: size.height))
        }
        return try PhotoPreparation.prepare(cameraImage: cropped)
    }
}

struct DatingPromptsField: View {
    @Binding var answers: [DatingPromptAnswer]

    @State private var isPickerPresented = false
    @State private var replacingID: String?
    @State private var pendingFocusID: String?
    @FocusState private var focusedID: String?

    var body: some View {
        VStack(spacing: 12) {
            ForEach($answers) { $answer in
                answerCard($answer)
            }
            if answers.count < DatingRules.maxAnswers {
                Button {
                    replacingID = nil
                    isPickerPresented = true
                } label: {
                    Label(answers.isEmpty ? "Выбрать вопрос" : "Добавить вопрос", systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        }
                        .contentShape(.rect(cornerRadius: 20))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.datingAccent)
            }
        }
        .animation(.snappy, value: answers.map(\.promptID))
        .dismissesKeyboardOnTap($focusedID)
        .sheet(isPresented: $isPickerPresented, onDismiss: {
            focusedID = pendingFocusID
            pendingFocusID = nil
        }) {
            DatingPromptPicker(excluded: Set(answers.map(\.promptID))) { prompt in
                if let replacingID, let index = answers.firstIndex(where: { $0.promptID == replacingID }) {
                    answers[index] = DatingPromptAnswer(promptID: prompt.id, answer: answers[index].answer)
                } else {
                    answers.append(DatingPromptAnswer(promptID: prompt.id, answer: ""))
                }
                pendingFocusID = prompt.id
            }
        }
    }

    private func answerCard(_ answer: Binding<DatingPromptAnswer>) -> some View {
        let id = answer.wrappedValue.promptID
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(DatingCatalog.promptText(id))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Menu {
                    Button("Другой вопрос", systemImage: "arrow.triangle.2.circlepath") {
                        replacingID = id
                        isPickerPresented = true
                    }
                    Button("Убрать", systemImage: "trash", role: .destructive) {
                        answers.removeAll { $0.promptID == id }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Действия с вопросом")
            }
            TextField("Ваш ответ", text: answer.answer, axis: .vertical)
                .font(.title3.weight(.semibold))
                .lineLimit(1...5)
                .focused($focusedID, equals: id)
                .onChange(of: answer.wrappedValue.answer) { _, newValue in
                    if newValue.count > DatingRules.answerLimit {
                        answer.wrappedValue.answer = String(newValue.prefix(DatingRules.answerLimit))
                    }
                }
            Text("\(answer.wrappedValue.answer.count) из \(DatingRules.answerLimit)")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .background(DatingMetrics.cardFill, in: .rect(cornerRadius: 20))
    }
}

private struct DatingPromptPicker: View {
    let excluded: Set<String>
    let onPick: (DatingPrompt) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(DatingCatalog.prompts.filter { !excluded.contains($0.id) }) { prompt in
                Button {
                    onPick(prompt)
                    dismiss()
                } label: {
                    Text(prompt.text)
                        .foregroundStyle(Color.primary)
                }
            }
            .navigationTitle("Вопрос")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DatingCloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct DatingInterestsField: View {
    @Binding var interestIDs: [String]

    @State private var rejectedTick = 0

    private var isFull: Bool { interestIDs.count >= DatingRules.maxInterests }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Выбрано \(interestIDs.count) из \(DatingRules.maxInterests)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(isFull ? Color.datingAccent : .secondary)
                .contentTransition(.numericText())
                .animation(.snappy, value: interestIDs.count)
                .phaseAnimator([0.0, -8, 8, -5, 5, 0], trigger: rejectedTick) { content, offset in
                    content.offset(x: offset)
                } animation: { _ in .linear(duration: 0.06) }
            ForEach(DatingCatalog.interestGroups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    DatingFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(group.interests) { interest in
                            chip(interest)
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: interestIDs)
        .sensoryFeedback(.warning, trigger: rejectedTick)
    }

    private func chip(_ interest: DatingInterest) -> some View {
        let isOn = interestIDs.contains(interest.id)
        return Button {
            if isOn {
                interestIDs.removeAll { $0 == interest.id }
            } else if !isFull {
                interestIDs.append(interest.id)
            } else {
                rejectedTick += 1
            }
        } label: {
            HStack(spacing: 5) {
                Text(interest.emoji)
                Text(interest.title)
            }
            .font(.subheadline.weight(isOn ? .semibold : .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .background(isOn ? Color.datingAccent : DatingMetrics.cardFill, in: .capsule)
            .opacity(!isOn && isFull ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .animation(.snappy(duration: 0.2), value: isOn)
    }
}

struct DatingAboutField: View {
    @Binding var about: String

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextField("Пара фраз о себе: чем занимаетесь, что любите", text: $about, axis: .vertical)
                .lineLimit(4...10)
                .focused($isFocused)
                .padding(16)
                .background(DatingMetrics.cardFill, in: .rect(cornerRadius: 20))
                .onChange(of: about) { _, newValue in
                    if newValue.count > DatingRules.aboutLimit {
                        about = String(newValue.prefix(DatingRules.aboutLimit))
                    }
                }
            Text("\(about.count) из \(DatingRules.aboutLimit)")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .dismissesKeyboardOnTap($isFocused)
    }
}
